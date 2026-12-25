package vn.navi.features.watch

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.adapters.huawei.HuaweiErrorCode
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
import vn.navi.features.dashboard.WatchDashboardController
import vn.navi.features.errors.ErrorCatalog

@OptIn(ExperimentalCoroutinesApi::class)
class WatchTransportCoordinatorTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchEventFrame(tripId: Int, eventType: Int, batPct: Int = 81): ByteArray {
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

    private class FakeXms : XmsTransportClient {
        var packages: Set<String> = setOf("com.xiaomi.wearable")
        var sendResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var autoAck: Boolean = true
        var sentCount: Int = 0
        var pingCount: Int = 0
        var releaseCount: Int = 0
        override fun installedCompanionPackages(): Set<String> = packages
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Xiaomi Band 9", 18, 86, mapOf("vn.navi.vela" to "1.0.0")))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(frame: XiaomiTxFrame, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            if (sendResult is XiaomiResult.Failure) return sendResult
            sentCount++
            if (autoAck) onAck(frame.seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> { pingCount++; return getInstalledList() }
        override fun releaseSession() { releaseCount++ }
    }

    private class FakeGatt : BleV2GattClient {
        var writtenCount: Int = 0
        var disconnectCount: Int = 0
        var autoAck: Boolean = true
        override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(seq: UByte, ciphertext: ByteArray, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
            writtenCount++
            if (autoAck) onAck(seq, true, null)
            return XiaomiResult.Success(Unit)
        }
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Xiaomi Band 9 Pro", 16, 79, emptyMap()))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() { disconnectCount++ }
    }

    private class FakeWearEngine : WearEngineClient {
        var sentCount: Int = 0
        var pingCount: Int = 0
        var releaseCount: Int = 0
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
            onResult(true, null)
            return HuaweiResult.Success(Unit)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> { pingCount++; return queryConnectedDevice() }
        override fun release() { releaseCount++ }
    }

    @Test
    fun pumpsTxPollsAndAcksOnlyWhenNavigatingAndSendsZeroPacketsWhenIdle() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = FakeXms()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, FakeGatt(), FakeWearEngine(),
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )

        // IDLE silence: 0 packets sent
        assertFalse(coordinator.pumpTxOnce(nowMs = 1_000L))
        assertEquals(0, xms.sentCount)
        assertEquals(0, coordinator.state.txAckedCount)

        // Start trip -> push sensor -> TX pump dispatches and calls ackTxFrame
        core.startTrip(0u)
        core.pushSensorSample(SensorSample(2_000uL, 10.7769, 106.7009, 5f, 10f, 90f, null, null, null))
        assertTrue(coordinator.pumpTxOnce(nowMs = 2_000L))
        assertEquals(1, xms.sentCount)
        assertEquals(1, coordinator.state.txAckedCount)

        // Failed transport must NOT ack frame and must surface Vietnamese localized error
        xms.sendResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "held")
        core.pushSensorSample(SensorSample(3_000uL, 10.7771, 106.7011, 5f, 10f, 90f, null, null, null))
        assertFalse(coordinator.pumpTxOnce(nowMs = 3_000L))
        assertEquals(1, coordinator.state.txAckedCount)
        assertEquals("BLE_SESSION_HELD_BY_COMPANION", coordinator.state.lastError?.code)
    }

    @Test
    fun enforcesTripIdFencingDetachNotEndTripAndMapRenderErrorMapping() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), FakeXms(), FakeGatt(), FakeWearEngine(),
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )
        val activeTripId = core.startTrip(0u).toInt()
        val wrongTripId = activeTripId + 77

        // Negative test: StopNav (8) and WatchDetached (9) with WRONG or ZERO trip_id MUST be dropped without altering trip
        assertNull(coordinator.onWatchBytesReceived(watchEventFrame(wrongTripId, eventType = 8), nowMs = 1_000L))
        assertNull(coordinator.onWatchBytesReceived(watchEventFrame(wrongTripId, eventType = 9), nowMs = 1_100L))
        assertNull(coordinator.onWatchBytesReceived(watchEventFrame(tripId = 0, eventType = 8), nowMs = 1_150L))
        assertEquals(TripState.NAVIGATING, core.getTripSnapshot().state)
        assertFalse(core.getTripSnapshot().watchDetached)
        assertEquals(3, coordinator.state.staleTripIdDrops)

        // Valid WatchDetached (9) keeps trip NAVIGATING (Detach != End Trip)
        assertNotNull(coordinator.onWatchBytesReceived(watchEventFrame(activeTripId, eventType = 9, batPct = 64), nowMs = 1_200L))
        assertEquals(TripState.NAVIGATING, core.getTripSnapshot().state)
        assertTrue(core.getTripSnapshot().watchDetached)
        assertEquals(64, coordinator.state.watchBatteryPct)

        // Valid MapRenderError (19) maps to localized WATCH_MAP_RENDER_ERROR
        assertNotNull(coordinator.onWatchBytesReceived(watchEventFrame(activeTripId, eventType = 19), nowMs = 1_300L))
        assertEquals("WATCH_MAP_RENDER_ERROR", coordinator.state.lastError?.code)

        // Malformed UWP frame maps to INVALID_UWP_FRAME without crashing
        assertNull(coordinator.onWatchBytesReceived(byteArrayOf(0x00, 0x01, 0x02), nowMs = 1_400L))
        assertEquals("INVALID_UWP_FRAME", coordinator.state.lastError?.code)

        // Valid StopNav (8) with matching trip_id ends trip cleanly
        assertNotNull(coordinator.onWatchBytesReceived(watchEventFrame(activeTripId, eventType = 8), nowMs = 1_500L))
        assertEquals(TripState.IDLE, core.getTripSnapshot().state)
    }

    @Test
    fun wiresDashboardButtonsAndSwitchesCleanlyBetweenXiaomiFallbackAndHuawei() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = FakeXms()
        val gatt = FakeGatt()
        val wearEngine = FakeWearEngine()
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, gatt, wearEngine,
            clockMs = { testScheduler.currentTime }, autoYieldScope = backgroundScope,
        )
        val dashboard = WatchDashboardController(core = core, watchCoordinator = coordinator)

        // Background ping strictly blocked
        assertFalse(dashboard.requestManualPing(isDashboardInForeground = false))
        assertEquals(0, xms.pingCount)

        // Foreground ping hits active Xiaomi adapter and updates battery/storage
        assertTrue(dashboard.requestManualPing(isDashboardInForeground = true))
        assertEquals(1, xms.pingCount)
        assertEquals(86, dashboard.state.watchBatteryPct)
        assertEquals(18, dashboard.state.freeStorageMb)

        // Yield button releases Xiaomi companion session
        dashboard.requestYieldBleToCompanion()
        assertEquals(1, xms.releaseCount)

        // Switch to Huawei WearEngine -> foreground ping + yield operate strictly on Huawei adapter
        dashboard.selectWatchVendor(WatchVendor.HUAWEI)
        assertTrue(dashboard.requestManualPing(isDashboardInForeground = true))
        assertEquals(1, wearEngine.pingCount)
        assertEquals(83, dashboard.state.watchBatteryPct)

        dashboard.requestYieldBleToCompanion()
        assertEquals(1, wearEngine.releaseCount)
    }
}
