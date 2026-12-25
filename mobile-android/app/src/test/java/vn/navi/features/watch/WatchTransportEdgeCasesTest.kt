package vn.navi.features.watch

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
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

@OptIn(ExperimentalCoroutinesApi::class)
class WatchTransportEdgeCasesTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchEventFrame(tripId: Int, eventType: Int, batPct: Int = 80): ByteArray {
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

    private class EdgeXms : XmsTransportClient {
        var sendResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var sentCount = 0
        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 16, 82))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(frame: XiaomiTxFrame, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            if (sendResult is XiaomiResult.Failure) return sendResult
            sentCount++
            onAck(frame.seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun releaseSession() = Unit
    }

    private class EdgeGatt : BleV2GattClient {
        var writtenCount = 0
        var disconnectCount = 0
        override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(seq: UByte, ciphertext: ByteArray, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            writtenCount++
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

    private class EdgeWearEngine : WearEngineClient {
        var sentCount = 0
        var asyncCallbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        var autoAck = true
        var receiver: ((ByteArray) -> Unit)? = null
        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5", "Huawei Watch Fit 5", 83))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
            receiver = onBytes
            return HuaweiResult.Success(Unit)
        }
        override fun unregisterReceiver() { receiver = null }
        override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> {
            sentCount++
            if (autoAck) onResult(true, null) else asyncCallbacks += onResult
            return HuaweiResult.Success(Unit)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() = Unit
    }

    @Test
    fun manualYieldDuringActiveTripStaysYieldedUntilResumedAndIdleYieldReconnectsCleanly() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = EdgeXms()
        val hw = EdgeWearEngine()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, EdgeGatt(), hw,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )

        // Start trip on Xiaomi -> yield mid-trip -> subsequent pumpTxOnce MUST send 0 packets while trip continues
        core.startTrip(0u)
        coordinator.yieldConnectionToCompanionApp(nowMs = 1_000L)
        core.pushSensorSample(SensorSample(2_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertFalse(coordinator.pumpTxOnce(nowMs = 2_000L))
        assertEquals(0, xms.sentCount)
        assertEquals(TripState.NAVIGATING, core.getTripSnapshot().state)

        // Foreground ping resumes connection for current trip
        assertTrue(coordinator.checkConnectionForeground(isDashboardInForeground = true, nowMs = 3_000L))
        core.pushSensorSample(SensorSample(3_500uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 3_500L))
        assertEquals(1, xms.sentCount)

        // Stop trip -> switch to Huawei -> yield while IDLE -> start new trip -> lazy reconnect sets connected=true
        core.stopTrip()
        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 4_000L)
        coordinator.yieldConnectionToCompanionApp(nowMs = 4_500L)
        assertFalse(coordinator.state.connected)
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(5_000uL, 10.78, 106.71, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 5_000L))
        assertTrue(coordinator.state.connected)
        assertEquals(1, hw.sentCount)
    }

    @Test
    fun asyncHuaweiUpdatingStuckSurfacesImmediatelyToCoordinatorAndRecoversViaClearStuckSession() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val hw = EdgeWearEngine().apply { autoAck = false }
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), EdgeXms(), EdgeGatt(), hw,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )
        val dashboard = WatchDashboardController(core, coordinator)

        dashboard.selectWatchVendor(WatchVendor.HUAWEI)
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(1_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 1_000L))

        // Async SDK_ERR_UPDATING_STUCK (206) fires -> coordinator state MUST surface error immediately
        hw.asyncCallbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_UPDATING_STUCK)
        assertEquals("HUAWEI_UPDATING_STUCK", coordinator.state.lastError?.code)
        dashboard.syncFromConnection(coordinator.state)
        assertEquals("HUAWEI_UPDATING_STUCK", dashboard.state.connectionError?.code)

        // Clear stuck session via dashboard recovers without disconnecting Huawei
        dashboard.requestClearStuckSession()
        assertNull(coordinator.state.lastError)
        assertNull(dashboard.state.connectionError)
        hw.autoAck = true
        core.pushSensorSample(SensorSample(2_500uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 2_500L))
        assertEquals(2, hw.sentCount)

        // End-to-end Base64 inbound WatchDetached (9) via Huawei WearEngine updates state & keeps trip NAVIGATING
        val activeTripId = core.getTripSnapshot().tripId.toInt()
        val encodedDetach = java.util.Base64.getEncoder().encode(watchEventFrame(activeTripId, eventType = 9, batPct = 61))
        hw.receiver?.invoke(encodedDetach)
        assertTrue(coordinator.state.watchDetached)
        assertEquals(61, coordinator.state.watchBatteryPct)
        assertEquals(TripState.NAVIGATING, core.getTripSnapshot().state)
    }

    @Test
    fun staleTimerReadAfterTripEndCannotYieldBeforeTheOriginalDeadline() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val gatt = EdgeGatt()
        var staleRead = false
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), EdgeXms(), gatt, EdgeWearEngine(),
            clockMs = { if (staleRead) 1_000L else testScheduler.currentTime },
            autoYieldScope = backgroundScope,
        )
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }))
        core.startTrip(0u)
        coordinator.syncTripState()
        advanceTimeBy(45_000L)
        core.stopTrip()
        coordinator.syncTripState()
        // D-014: the background timer first observes an older timestamp than the foreground pump.
        staleRead = true
        runCurrent()
        staleRead = false
        advanceTimeBy(1L)
        assertFalse(coordinator.pumpTxOnce())
        assertTrue(coordinator.bleV2Adapter.isConnected())
        advanceTimeBy(29_998L)
        runCurrent()
        assertEquals(0, gatt.disconnectCount)
        advanceTimeBy(1L)
        runCurrent()
        assertFalse(coordinator.bleV2Adapter.isConnected())
        assertFalse(coordinator.pumpTxOnce())
        assertEquals(1, gatt.disconnectCount)
        assertEquals(1, coordinator.state.yieldCount)
    }

    @Test
    fun noPrematureAutoYieldOnStaleSampleFallbackToBleV2VendorCleanupAndCorruptEventGuard() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = EdgeXms()
        val gatt = EdgeGatt()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, gatt, EdgeWearEngine(),
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )

        // Authenticate BLE V2 -> start trip -> stale lastSampleMs=5_000 -> stopTrip at 45_000 -> MUST NOT yield at 45_001
        assertTrue(coordinator.authenticateXiaomiBleV2(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }))
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(5_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 5_000L))
        core.stopTrip()
        coordinator.syncTripState(nowMs = 45_000L)
        assertFalse(coordinator.pumpTxOnce(nowMs = 45_001L))
        assertTrue(coordinator.bleV2Adapter.isConnected())
        assertFalse(coordinator.pumpTxOnce(nowMs = 74_999L))
        assertTrue(coordinator.bleV2Adapter.isConnected())
        assertFalse(coordinator.pumpTxOnce(nowMs = 75_000L))
        assertFalse(coordinator.bleV2Adapter.isConnected())

        // XMS held by companion falls back cleanly when BLE V2 is authenticated
        coordinator.selectVendor(WatchVendor.XIAOMI, nowMs = 76_000L)
        assertTrue(coordinator.bleV2Adapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 2 }) is XiaomiResult.Success)
        xms.sendResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "held")
        val tripId = core.startTrip(0u).toInt()
        core.pushSensorSample(SensorSample(77_000uL, 10.77, 106.70, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 77_000L))
        assertEquals(ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK, coordinator.state.transport)
        assertTrue(coordinator.state.connected)
        assertNull(coordinator.state.lastError)

        // Switching to Huawei disconnects lingering BLE V2 connection
        val disconnectsBefore = gatt.disconnectCount
        coordinator.selectVendor(WatchVendor.HUAWEI, nowMs = 78_000L)
        assertFalse(coordinator.bleV2Adapter.isConnected())
        assertEquals(disconnectsBefore + 1, gatt.disconnectCount)

        // Corrupt 0x05 event_type (255) and out-of-range battery (250) rejected cleanly as INVALID_UWP_FRAME
        val batBefore = coordinator.state.watchBatteryPct
        assertNull(coordinator.onWatchBytesReceived(watchEventFrame(tripId, eventType = 255, batPct = 50), nowMs = 79_000L))
        assertEquals("INVALID_UWP_FRAME", coordinator.state.lastError?.code)
        assertNull(coordinator.onWatchBytesReceived(watchEventFrame(tripId, eventType = 7, batPct = 250), nowMs = 79_100L))
        assertEquals("INVALID_UWP_FRAME", coordinator.state.lastError?.code)
        assertEquals(batBefore, coordinator.state.watchBatteryPct)
    }
}
