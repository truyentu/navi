package vn.navi.features.watch

import java.util.Base64
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.HuaweiWatchDevice
import vn.navi.adapters.huawei.WearEngineAdapter
import vn.navi.adapters.huawei.WearEngineClient
import vn.navi.adapters.xiaomi.BleV2FallbackAdapter
import vn.navi.adapters.xiaomi.BleV2GattClient
import vn.navi.adapters.xiaomi.BleV2Step2Challenge
import vn.navi.adapters.xiaomi.WatchPreFlightInfo
import vn.navi.adapters.xiaomi.XiaomiErrorCode
import vn.navi.adapters.xiaomi.XiaomiResult
import vn.navi.adapters.xiaomi.XiaomiTxFrame
import vn.navi.adapters.xiaomi.XmsTransportClient
import vn.navi.core.NaviCoreGateway
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.CallAlertInput
import vn.navi.core.mock.SensorSample
import vn.navi.core.mock.TripSnapshot
import vn.navi.core.mock.TripState
import vn.navi.core.mock.UwpFrame
import vn.navi.core.mock.encodeUwpFrame
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.listeners.NotificationSnapshot
import vn.navi.features.listeners.ZaloCallAlertBridge
import vn.navi.features.listeners.ZaloIncomingClassifier

@OptIn(ExperimentalCoroutinesApi::class)
class WatchTransportHardeningTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchEventFrame(tripId: Int, eventType: Int, batPct: Int = 79): ByteArray {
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

    private class HardeningXms : XmsTransportClient {
        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 18, 84, mapOf("vn.navi.vela" to "1.0.0")))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(frame: XiaomiTxFrame, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            onAck(frame.seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun releaseSession() = Unit
    }

    private class HardeningGatt : BleV2GattClient {
        var connectResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var writeHandler: (UByte, ByteArray, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { seq, _, onAck -> onAck(seq, true, null); XiaomiResult.Success(Unit) }
        override fun connect(): XiaomiResult<Unit> = connectResult
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(seq: UByte, ciphertext: ByteArray, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> =
            writeHandler(seq, ciphertext, onAck)
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 16, 80))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() = Unit
    }

    private class HardeningWearEngine : WearEngineClient {
        var autoAck = true
        var receiver: ((ByteArray) -> Unit)? = null
        var registerCount = 0
        val pending = mutableListOf<(Boolean, Int?) -> Unit>()
        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5", "Huawei Watch Fit 5", 83))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
            registerCount++
            receiver = onBytes
            return HuaweiResult.Success(Unit)
        }
        override fun unregisterReceiver() { receiver = null }
        override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> {
            if (autoAck) onResult(true, null) else pending += onResult
            return HuaweiResult.Success(Unit)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() { receiver = null }
    }

    @Test
    fun huaweiSdk7ThenCheckConnectionForegroundReRegistersReceiver() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val hw = HardeningWearEngine().apply { autoAck = false }
        val coordinator = WatchTransportCoordinator(core, loadCatalog(), HardeningXms(), HardeningGatt(), hw, autoYieldScope = backgroundScope)

        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 1_000L)
        val tripId = core.startTrip(0u).toInt()
        core.pushSensorSample(SensorSample(1_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_000L))

        // Simulate Huawei Health daemon restart dropping receiver + firing SDK 7
        val regBefore = hw.registerCount
        hw.receiver = null
        hw.pending.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_NO_DEVICE_OR_DISCONNECTED)
        assertFalse(coordinator.state.connected)

        // Foreground ping MUST call connectWithReceiver() so receiver is restored for 0x05 events
        assertTrue(coordinator.checkConnectionForeground(isDashboardInForeground = true, nowMs = 2_000L))
        assertTrue("checkConnectionForeground after SDK 7 must re-register receiver", hw.registerCount > regBefore)
        assertNotNull(hw.receiver)
        hw.receiver!!.invoke(Base64.getEncoder().encode(watchEventFrame(tripId, eventType = 9, batPct = 71)))
        assertTrue(coordinator.state.watchDetached)
    }

    @Test
    fun authenticateXiaomiBleV2OnHuaweiPreservesHuaweiConnectedOnFailureAndUpdatesModelOnSuccess() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val gatt = HardeningGatt()
        val hw = HardeningWearEngine()
        val coordinator = WatchTransportCoordinator(core, loadCatalog(), HardeningXms(), gatt, hw, autoYieldScope = backgroundScope)

        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 1_000L)
        assertTrue(coordinator.state.connected)
        assertEquals("Huawei Watch Fit 5", coordinator.state.modelName)

        // Failure with a DISCONNECT_ERROR_CODE (BLE_SESSION_HELD_BY_COMPANION) must NOT corrupt active Huawei connected=true
        gatt.connectResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "mi-fitness")
        assertFalse(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }))
        assertEquals(WatchVendor.HUAWEI, coordinator.state.vendor)
        assertTrue("Failed Xiaomi BLE V2 auth must not mark active Huawei disconnected", coordinator.state.connected)

        // Success switching from Huawei must update modelName away from Huawei Watch Fit 5
        gatt.connectResult = XiaomiResult.Success(Unit)
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 2 }))
        assertEquals(WatchVendor.XIAOMI, coordinator.state.vendor)
        assertNotEquals("Model name must update from Huawei Watch Fit 5", "Huawei Watch Fit 5", coordinator.state.modelName)
    }

    @Test
    fun bleV2TickLinkLossPreservesCoreP0FrameAndInactiveVendorAsyncErrorIsIgnored() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val gatt = HardeningGatt()
        val hw = HardeningWearEngine()
        val coordinator = WatchTransportCoordinator(core, loadCatalog(), HardeningXms(), gatt, hw, autoYieldScope = backgroundScope)

        // Capture old Huawei receiver reference before switching to Xiaomi
        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 500L)
        val staleHuaweiReceiver = hw.receiver!!
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }, nowMs = 600L))
        assertNull(coordinator.state.lastError)

        // Stale async error delivered via old Huawei receiver must not corrupt active Xiaomi state
        staleHuaweiReceiver.invoke("%%%bad-base64%%%".toByteArray())
        assertNull("Inactive vendor async error must not overwrite active vendor lastError", coordinator.state.lastError)
        assertTrue("Inactive vendor async error must not overwrite active vendor connected", coordinator.state.connected)

        // BLE V2 tick() link-loss must NOT pop & drop pending core P0 CallAlert or emit BLE_LINK_LOST twice
        core.startTrip(0u)
        var writes = 0
        gatt.writeHandler = { _, _, _ ->
            writes++
            if (writes == 1) XiaomiResult.Success(Unit) // stalls until 800ms Force-Unlock
            else XiaomiResult.Failure(XiaomiErrorCode.BLE_LINK_LOST, "gatt-drop")
        }
        core.pushSensorSample(SensorSample(1_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_000L))
        core.pushSensorSample(SensorSample(1_100uL, 10.78, 106.71, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_100L)) // queued behind stalled frame 1

        // Enqueue critical P0 Zalo call in core right before Force-Unlock tick fails with BLE_LINK_LOST
        core.pushIncomingCall(CallAlertInput(9u, 1u, "Anh Bao", isRinging = true, isEnded = false, isVideoCall = false))
        var linkLostEmissions = 0
        val job = launch(UnconfinedTestDispatcher(testScheduler), start = CoroutineStart.UNDISPATCHED) {
            coordinator.stateFlow.collect { if (it.lastError?.code == "BLE_LINK_LOST") linkLostEmissions++ }
        }
        assertFalse(coordinator.pumpTxOnce(nowMs = 1_000L + BleV2FallbackAdapter.FORCE_UNLOCK_MS))
        job.cancel()

        assertEquals("BLE_LINK_LOST must emit once", 1, linkLostEmissions)
        assertNotNull("Pending P0 CallAlert in core must NOT be dropped when tick() loses BLE link", core.pollNextTxFrame(2_000uL))
    }

    @Test
    fun zaloCallBridgeDropsStale0x06AtomicallyWhenStopTripRacesAndClearsStaleActiveCalls() {
        val base = StubNaviCoreGateway.createDefault()
        var stopOnSnapshotCheck = false
        val racingCore = object : NaviCoreGateway by base {
            override fun getTripSnapshot(): TripSnapshot {
                val snap = base.getTripSnapshot()
                if (stopOnSnapshotCheck) {
                    stopOnSnapshotCheck = false
                    base.stopTrip()
                }
                return snap
            }
        }
        var enqueued = 0
        val bridge = ZaloCallAlertBridge(ZaloIncomingClassifier(), racingCore, onlyWhenNavigating = true) { enqueued++ }
        val notif = NotificationSnapshot(
            key = "0|com.zing.zalo|900|null|1000",
            packageName = "com.zing.zalo",
            title = "Anh Khoa",
            text = "Cuộc gọi thoại đến",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Nghe", "Từ chối"),
            postedAtMs = 1_000L,
        )

        base.startTrip(0u)
        stopOnSnapshotCheck = true
        // Trip stops right after getTripSnapshot() returned NAVIGATING -> atomic push must reject & leak 0 packets!
        assertNull(bridge.onNotificationPosted(notif, nowMs = 1_000L))
        assertEquals(0, enqueued)
        base.startTrip(0u)
        assertNull("Stale 0x06 from racing stopTrip must not leak into Trip 2", base.pollNextTxFrame(2_000uL))

        // Active call from Trip 1 followed by IDLE notification must clear stale activeRinging for Trip 2
        assertNotNull(bridge.onNotificationPosted(notif, nowMs = 3_000L))
        assertNotNull(base.pollNextTxFrame(3_010uL))
        base.stopTrip()
        bridge.onNotificationPosted(notif.copy(key = "other"), nowMs = 4_000L)
        base.startTrip(0u)
        assertNull("Stale activeRinging from Trip 1 must be cleared on IDLE", bridge.onNotificationRemoved(notif.key, nowMs = 5_000L))
    }
}
