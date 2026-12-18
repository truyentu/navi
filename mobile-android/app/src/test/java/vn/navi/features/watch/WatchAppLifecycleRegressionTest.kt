package vn.navi.features.watch

import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.HuaweiWatchDevice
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
import vn.navi.data.NaviApiClient
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.listeners.NotificationSnapshot
import vn.navi.features.listeners.ZaloCallAlertBridge
import vn.navi.features.listeners.ZaloIncomingClassifier
import vn.navi.features.routing.MapRoutingController

@OptIn(ExperimentalCoroutinesApi::class)
class WatchAppLifecycleRegressionTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchEventFrame(tripId: Int, eventType: Int, batPct: Int = 78): ByteArray {
        val payload = byteArrayOf(
            (tripId and 0xFF).toByte(),
            ((tripId shr 8) and 0xFF).toByte(),
            eventType.toByte(),
            0, 0, 0, 0,
            batPct.toByte(),
            52,
        )
        return encodeUwpFrame(UwpFrame(5u, 1u, 0u, payload))
    }

    private class StubXms : XmsTransportClient {
        var sendResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 18, 84, mapOf("vn.navi.vela" to "1.0.0")))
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

    private class StubGatt : BleV2GattClient {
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
            XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 16, 80))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() { disconnectCount++ }
    }

    private class StubWearEngine : WearEngineClient {
        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5", "Watch Fit 5", 80))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> = HuaweiResult.Success(Unit)
        override fun unregisterReceiver() = Unit
        override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> {
            onResult(true, null)
            return HuaweiResult.Success(Unit)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() = Unit
    }

    @Test
    fun appLevelAutoYield30sTimerFiresWithoutPumpTxOnceAndCancelsWhenTripResumes() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val gatt = StubGatt()
        val coordinator = WatchTransportCoordinator(
            core = core,
            catalog = loadCatalog(),
            xmsClient = StubXms(),
            bleV2GattClient = gatt,
            wearEngineClient = StubWearEngine(),
            clockMs = { testScheduler.currentTime },
            autoYieldScope = backgroundScope,
        )

        // Authenticate BLE V2, start trip, then stop trip -> NO pumpTxOnce called during IDLE!
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }))
        core.startTrip(0u)
        coordinator.syncTripState(testScheduler.currentTime)
        advanceTimeBy(5_000L)
        core.stopTrip()
        coordinator.syncTripState(testScheduler.currentTime)
        val writesBeforeIdle = gatt.writeCount

        // Repeated syncTripState(IDLE) at +10s must NOT reset countdown
        advanceTimeBy(10_000L)
        coordinator.syncTripState(testScheduler.currentTime)
        advanceTimeBy(19_999L)
        runCurrent()
        assertTrue("Must still be connected at 29_999ms", coordinator.bleV2Adapter.isConnected())

        // At exactly 30_000ms, app-level timer auto-yields with 0 packets sent
        advanceTimeBy(1L)
        runCurrent()
        assertFalse("App-level 30s timer must auto-yield without pumpTxOnce", coordinator.bleV2Adapter.isConnected())
        assertFalse(coordinator.state.connected)
        assertEquals(1, gatt.disconnectCount)
        assertEquals(writesBeforeIdle, gatt.writeCount)

        // Reconnect, stop trip, then start a new trip at 15s -> timer MUST cancel and NOT disconnect at 30s
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 2 }))
        advanceTimeBy(15_000L)
        core.startTrip(0u)
        coordinator.syncTripState(testScheduler.currentTime)
        advanceTimeBy(60_000L)
        runCurrent()
        assertTrue("Active trip must cancel pending auto-yield timer", coordinator.bleV2Adapter.isConnected())
        assertEquals(1, gatt.disconnectCount)
    }

    @Test
    fun watchStopNavEmitsStopEventUpdatesRoutingSnapshotAndSchedulesBleAutoYield() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val catalog = loadCatalog()
        val gatt = StubGatt()
        val coordinator = WatchTransportCoordinator(
            core = core,
            catalog = catalog,
            xmsClient = StubXms(),
            bleV2GattClient = gatt,
            wearEngineClient = StubWearEngine(),
            clockMs = { testScheduler.currentTime },
            autoYieldScope = backgroundScope,
        )
        val routing = MapRoutingController(core, NaviApiClient("http://127.0.0.1:1", "tok"), catalog)
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 3 }))

        val started = routing.startNavigation(0u)
        val activeTripId = started.tripSnapshot!!.tripId
        coordinator.syncTripState(testScheduler.currentTime)

        val stoppedTripIds = mutableListOf<UShort>()
        val collectJob = launch(UnconfinedTestDispatcher(testScheduler), start = CoroutineStart.UNDISPATCHED) {
            coordinator.watchStopEvents.collect { stoppedTripIds += it }
        }

        // Watch sends StopNav (0x05/8) for matching trip_id
        assertNotNull(coordinator.onWatchBytesReceived(watchEventFrame(activeTripId.toInt(), eventType = 8), testScheduler.currentTime))
        collectJob.cancel()

        assertEquals(listOf(activeTripId), stoppedTripIds)
        assertEquals(TripState.IDLE, core.getTripSnapshot().state)
        assertEquals(TripState.IDLE, routing.refreshTripSnapshot().tripSnapshot?.state)

        // Auto-yield timer automatically armed by StopNav -> yields at 30_000ms
        advanceTimeBy(30_000L)
        runCurrent()
        assertFalse(coordinator.bleV2Adapter.isConnected())
        assertEquals(1, gatt.disconnectCount)
    }

    @Test
    fun zaloBridgeOnlyWhenNavigatingDropsIdleCallsSoNextTripStartsCleanAndSyncFailureEmitsErrorOnce() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        var enqueuedCount = 0
        val bridge = ZaloCallAlertBridge(
            classifier = ZaloIncomingClassifier(),
            core = core,
            onlyWhenNavigating = true,
        ) { enqueuedCount++ }
        val ringing = NotificationSnapshot(
            key = "0|com.zing.zalo|301|null|1000",
            packageName = "com.zing.zalo",
            title = "Chị Lan",
            text = "Cuộc gọi thoại đến",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Nghe", "Từ chối"),
            postedAtMs = 1_000L,
        )

        // While IDLE: MUST NOT push 0x06 into core TX queue or invoke callback
        assertNull(bridge.onNotificationPosted(ringing, nowMs = 1_000L))
        assertNull(bridge.onNotificationRemoved(ringing.key, nowMs = 2_000L))
        assertEquals(0, enqueuedCount)

        // Starting a new trip MUST NOT see any stale 0x06 call packet
        core.startTrip(0u)
        assertNull("No stale 0x06 call may leak from IDLE into new trip", core.pollNextTxFrame(3_000uL))

        // While NAVIGATING: incoming Zalo call enqueues 0x06 immediately
        assertNotNull(bridge.onNotificationPosted(ringing, nowMs = 4_000L))
        assertEquals(1, enqueuedCount)
        assertNotNull(core.pollNextTxFrame(4_010uL))

        // Verify sync failure without fallback emits error state ONCE (no double recordError)
        val xms = StubXms().apply {
            sendResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "held")
        }
        val coordinator = WatchTransportCoordinator(core, loadCatalog(), xms, StubGatt(), StubWearEngine(), autoYieldScope = backgroundScope)
        core.pushSensorSample(SensorSample(5_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        var errorEmissions = 0
        val job = launch(UnconfinedTestDispatcher(testScheduler), start = CoroutineStart.UNDISPATCHED) {
            coordinator.stateFlow.collect { if (it.lastError != null) errorEmissions++ }
        }
        assertFalse(coordinator.pumpTxOnce(nowMs = 5_000L))
        job.cancel()
        assertEquals("Synchronous failure must emit lastError once", 1, errorEmissions)
    }
}
