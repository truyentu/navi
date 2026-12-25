package vn.navi.features.watch

import java.util.Base64
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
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
import vn.navi.core.mock.CallAlertInput
import vn.navi.core.mock.SensorSample
import vn.navi.core.mock.UwpFrame
import vn.navi.core.mock.encodeUwpFrame
import vn.navi.features.errors.ErrorCatalog

class WatchTransportSoakTest {

    private fun loadCatalog(): ErrorCatalog {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        return ErrorCatalog.fromJson(stream.bufferedReader(Charsets.UTF_8).readText())
    }

    private fun watchHeartbeatFrame(tripId: Int, seq: Int, batPct: Int): ByteArray {
        val payload = byteArrayOf(
            (tripId and 0xFF).toByte(),
            ((tripId shr 8) and 0xFF).toByte(),
            7, // Telemetry / heartbeat event_type in 1..19
            0, 0, 0, 0,
            batPct.toByte(),
            52,
        )
        return encodeUwpFrame(UwpFrame(5u, (seq and 0xFF).toUByte(), 0u, payload))
    }

    @Test
    fun soakFullRideLifecycleXiaomiBleV2AutoYield30sAndHuawei1HzCycle() = runTest {
        val core = StubNaviCoreGateway.createDefault()
        val xms = object : XmsTransportClient {
            override fun installedCompanionPackages(): Set<String> = emptySet()
            override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun uninstallApp(appId: String): XiaomiResult<Unit> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun sendMessage(frame: XiaomiTxFrame, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun ping(): XiaomiResult<WatchPreFlightInfo> =
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
            override fun releaseSession() = Unit
        }
        var bleWrites = 0
        var bleYields = 0
        val gatt = object : BleV2GattClient {
            override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
                XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 5 }, ByteArray(32) { 6 }))
            override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun writeEncryptedFrame(seq: UByte, ciphertext: ByteArray, onAck: (UByte, Boolean, XiaomiErrorCode?) -> Unit): XiaomiResult<Unit> {
                bleWrites++
                onAck(seq, true, null)
                return XiaomiResult.Success(Unit)
            }
            override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
                XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 16, 75))
            override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
            override fun disconnectAndYield() { bleYields++ }
        }
        var hwWrites = 0
        var hwReceiver: ((ByteArray) -> Unit)? = null
        val wearEngine = object : WearEngineClient {
            override fun isCompanionInstalled(): Boolean = true
            override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
                HuaweiResult.Success(HuaweiWatchDevice("fit5", "Watch Fit 5", 80))
            override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
                hwReceiver = onBytes
                return HuaweiResult.Success(Unit)
            }
            override fun unregisterReceiver() { hwReceiver = null }
            override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> {
                hwWrites++
                onResult(true, null)
                return HuaweiResult.Success(Unit)
            }
            override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
            override fun release() { hwReceiver = null }
        }

        var nowMs = 1_000L
        val coordinator = WatchTransportCoordinator(
            core, loadCatalog(), xms, gatt, wearEngine,
            clockMs = { nowMs }, autoYieldScope = backgroundScope,
        )
        assertTrue(
            coordinator.authenticateXiaomiBleV2(
                rawAuthKeyCandidates = listOf("00112233445566778899aabbccddeeff"),
                phoneNonce16 = ByteArray(16) { 1 },
            ),
        )

        // Phase 1: 1,200 ticks Xiaomi BLE V2 fallback + P0 Zalo incoming calls + interleaved RX
        val bleTripId = core.startTrip(0u).toInt()
        var bleRxCount = 0
        for (i in 1..1_200) {
            nowMs += 1_000L
            core.pushSensorSample(SensorSample(nowMs.toULong(), 10.77 + i * 1e-5, 106.70, 5f, 9f, 90f, null, null, null))
            if (i % 150 == 0) {
                core.pushIncomingCall(CallAlertInput((i / 150).toUShort(), 1u, "Anh Nam", true, false, false))
            }
            while (coordinator.pumpTxOnce(nowMs)) { /* drain */ }
            if (i % 60 == 0) {
                val act = coordinator.onBleV2EncryptedBytesReceived(watchHeartbeatFrame(bleTripId, i, 74), nowMs)
                assertNotNull(act)
                bleRxCount++
            }
        }
        assertTrue(bleWrites >= 1_200)
        assertEquals(20, bleRxCount)
        assertEquals(bleWrites, coordinator.state.txAckedCount)
        assertEquals(74, coordinator.state.watchBatteryPct)

        // End trip -> Auto-Yield BLE at 30_000ms + 0 packets during IDLE
        core.stopTrip()
        coordinator.syncTripState(nowMs)
        val writesAtEnd = bleWrites
        nowMs += 29_999L
        assertFalse(coordinator.pumpTxOnce())
        assertTrue(coordinator.bleV2Adapter.isConnected())
        nowMs += 1L
        assertFalse(coordinator.pumpTxOnce())
        assertFalse(coordinator.bleV2Adapter.isConnected())
        assertEquals(1, bleYields)
        assertEquals(writesAtEnd, bleWrites)

        // Phase 2: Switch to Huawei WearEngine -> 1,200 ticks continuous cycle + interleaved RX + IDLE silence
        nowMs += 1_000L
        coordinator.selectVendor(WatchVendor.HUAWEI)
        val hwTripId = core.startFreeRide().toInt()
        nowMs += 1_000L
        for (i in 1..1_200) {
            nowMs += 1_000L
            core.pushSensorSample(SensorSample(nowMs.toULong(), 10.80 + i * 1e-5, 106.75, 5f, 11f, 45f, null, null, null))
            assertTrue(coordinator.pumpTxOnce(nowMs))
            if (i % 100 == 0) {
                val b64 = Base64.getEncoder().encode(watchHeartbeatFrame(hwTripId, i, 68))
                hwReceiver!!.invoke(b64)
            }
        }
        assertEquals(1_200, hwWrites)
        assertEquals(68, coordinator.state.watchBatteryPct)

        core.stopTrip()
        coordinator.syncTripState(nowMs)
        repeat(600) { s -> assertFalse(coordinator.pumpTxOnce(nowMs + (s + 1) * 1_000L)) }
        assertEquals(1_200, hwWrites)
    }
}
