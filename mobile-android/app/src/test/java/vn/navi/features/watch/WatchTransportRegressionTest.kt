package vn.navi.features.watch

import java.util.Base64
import java.util.concurrent.Callable
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.HuaweiWatchDevice
import vn.navi.adapters.huawei.WearEngineAdapter
import vn.navi.adapters.huawei.WearEngineClient
import vn.navi.adapters.xiaomi.BleV2GattClient
import vn.navi.adapters.xiaomi.BleV2Step2Challenge
import vn.navi.adapters.xiaomi.WatchPreFlightInfo
import vn.navi.adapters.xiaomi.XiaomiErrorCode
import vn.navi.adapters.xiaomi.XiaomiResult
import vn.navi.adapters.xiaomi.XiaomiTxFrame
import vn.navi.adapters.xiaomi.XmsTransportClient
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.SensorSample
import vn.navi.core.mock.TripState
import vn.navi.core.mock.UwpFrame
import vn.navi.core.mock.encodeUwpFrame
import vn.navi.features.dashboard.WatchDashboardController
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.listeners.NotificationSnapshot
import vn.navi.features.listeners.ZaloCallAlertBridge
import vn.navi.features.listeners.ZaloIncomingClassifier

@OptIn(ExperimentalCoroutinesApi::class)
class WatchTransportRegressionTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchEventFrame(tripId: Int, eventType: Int, batPct: Int = 77): ByteArray {
        val payload = byteArrayOf(
            (tripId and 0xFF).toByte(),
            ((tripId shr 8) and 0xFF).toByte(),
            eventType.toByte(),
            0, 0, 0, 0,
            batPct.toByte(),
            50,
        )
        return encodeUwpFrame(UwpFrame(5u, 1u, 0u, payload))
    }

    private class RegXms : XmsTransportClient {
        var sendResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var appVersion: String = "2.3.4"
        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 18, 84, mapOf("vn.navi.vela" to appVersion)))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(frame: XiaomiTxFrame, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            if (sendResult is XiaomiResult.Failure) return sendResult
            onAck(frame.seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun releaseSession() = Unit
    }

    private class RegGatt : BleV2GattClient {
        var writeCount = 0
        var disconnectCount = 0
        override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(seq: UByte, ciphertext: ByteArray, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            writeCount++
            onAck(seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 16, 80, mapOf("vn.navi.vela" to "2.3.4")))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() { disconnectCount++ }
    }

    private class RegWearEngine : WearEngineClient {
        var autoAck = true
        var connectRegisterCalls = 0
        var releaseCalls = 0
        var sentCount = 0
        var receiver: ((ByteArray) -> Unit)? = null
        val pendingCallbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5", "Huawei Watch Fit 5", 83))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
            connectRegisterCalls++
            receiver = onBytes
            return HuaweiResult.Success(Unit)
        }
        override fun unregisterReceiver() { receiver = null }
        override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> {
            sentCount++
            if (autoAck) onResult(true, null) else pendingCallbacks += onResult
            return HuaweiResult.Success(Unit)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() { releaseCalls++; receiver = null }
    }

    @Test
    fun huaweiReleaseThenPingForegroundReRegistersReceiverForInbound0x05() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val hw = RegWearEngine()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), RegXms(), RegGatt(), hw,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )

        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 1_000L)
        coordinator.yieldConnectionToCompanionApp(nowMs = 1_500L)
        assertNull(hw.receiver)

        assertTrue(coordinator.checkConnectionForeground(isDashboardInForeground = true, nowMs = 2_000L))
        assertNotNull("checkConnectionForeground must re-register Huawei receiver", hw.receiver)

        val tripId = core.startTrip(0u).toInt()
        coordinator.syncTripState(nowMs = 2_100L)
        hw.receiver!!.invoke(Base64.getEncoder().encode(watchEventFrame(tripId, eventType = 9, batPct = 66)))
        assertTrue(coordinator.state.watchDetached)
        assertEquals(66, coordinator.state.watchBatteryPct)
    }

    @Test
    fun asyncHuaweiSdk7ClearsConnectedAndAutoReconnectsOnNextPump() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val hw = RegWearEngine().apply { autoAck = false }
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), RegXms(), RegGatt(), hw,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )

        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 1_000L)
        val regBefore = hw.connectRegisterCalls
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(1_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_000L))
        assertTrue(coordinator.state.connected)

        // Async SDK 7 (BLE_LINK_LOST) -> MUST set coordinator.state.connected = false
        hw.pendingCallbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_NO_DEVICE_OR_DISCONNECTED)
        assertFalse("Async SDK 7 must clear coordinator.state.connected", coordinator.state.connected)
        assertEquals("BLE_LINK_LOST", coordinator.state.lastError?.code)

        // Next pumpTxOnce MUST auto-reconnect and transmit cleanly
        hw.autoAck = true
        core.pushSensorSample(SensorSample(2_000uL, 10.78, 106.71, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 2_000L))
        assertTrue("Auto-reconnect must restore connected=true", coordinator.state.connected)
        assertTrue(hw.connectRegisterCalls > regBefore)
    }

    @Test
    fun syncsAppVersionAndWatchDetachedClearsXiaomiConnectedOnClearSessionAndReleasesHuaweiOnBleV2Auth() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = RegXms().apply { appVersion = "2.3.4" }
        val hw = RegWearEngine()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, RegGatt(), hw,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )
        val dashboard = WatchDashboardController(core, coordinator)

        assertTrue(dashboard.requestManualPing(isDashboardInForeground = true))
        assertEquals("2.3.4", dashboard.state.watchAppVersion)
        assertTrue(coordinator.state.connected)

        // clearStuckSession on Xiaomi yields adapters and MUST mark connected=false
        coordinator.clearStuckSession(nowMs = 1_000L)
        assertFalse("clearStuckSession on Xiaomi must set connected=false", coordinator.state.connected)

        // Switching from Huawei directly via authenticateXiaomiBleV2 MUST release Huawei connection
        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 2_000L)
        assertNotNull(hw.receiver)
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }, nowMs = 2_500L))
        assertTrue("authenticateXiaomiBleV2 must release outgoing Huawei adapter", hw.releaseCalls >= 1)
        assertNull(hw.receiver)

        // WatchDetached synced back to false after trip stops and syncTripState runs
        val tripId = core.startTrip(0u).toInt()
        coordinator.onWatchBytesReceived(watchEventFrame(tripId, eventType = 9), nowMs = 3_000L)
        assertTrue(coordinator.state.watchDetached)
        core.stopTrip()
        coordinator.syncTripState(nowMs = 3_500L)
        assertFalse("syncTripState(IDLE) must clear stale watchDetached", coordinator.state.watchDetached)
    }

    @Test
    fun xmsToBleV2FallbackDoesNotFlashTransientErrorOnStateFlow() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = RegXms().apply {
            sendResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "mi-fitness")
        }
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, RegGatt(), RegWearEngine(),
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )
        assertTrue(coordinator.bleV2Adapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }) is XiaomiResult.Success)
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(1_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))

        val observedErrors = mutableListOf<String?>()
        val job = launch(UnconfinedTestDispatcher(testScheduler), start = CoroutineStart.UNDISPATCHED) {
            coordinator.stateFlow.collect { observedErrors += it.lastError?.code }
        }
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_000L))
        job.cancel()

        assertTrue("Auto-fallback must not flash transient error: $observedErrors", observedErrors.none { it != null })
        assertEquals(ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK, coordinator.state.transport)
    }

    @Test
    fun zaloCallAlertBridgeInvokesCallbackOutsideLock() {
        val core = StubNaviCoreGateway.createDefault()
        val pool = Executors.newSingleThreadExecutor()
        try {
            lateinit var bridge: ZaloCallAlertBridge
            bridge = ZaloCallAlertBridge(ZaloIncomingClassifier(), core) {
                // Calling clearActiveCalls() from another thread MUST NOT deadlock while inside onCallEnqueued
                pool.submit(Callable { bridge.clearActiveCalls(); true }).get(1, TimeUnit.SECONDS)
            }
            val notif = NotificationSnapshot(
                key = "0|com.zing.zalo|77|null|1000",
                packageName = "com.zing.zalo",
                title = "Anh Minh",
                text = "Cuộc gọi thoại đến",
                subText = null,
                category = NotificationSnapshot.CATEGORY_CALL,
                flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
                usesChronometer = false,
                actionTitles = listOf("Nghe", "Từ chối"),
                postedAtMs = 5_000L,
            )
            assertNotNull(bridge.onNotificationPosted(notif, nowMs = 5_000L))
            assertEquals(TripState.IDLE, core.getTripSnapshot().state)
        } finally {
            pool.shutdownNow()
        }
    }
}
