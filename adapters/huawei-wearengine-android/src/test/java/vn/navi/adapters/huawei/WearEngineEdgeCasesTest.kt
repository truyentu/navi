package vn.navi.adapters.huawei

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WearEngineEdgeCasesTest {

    private class EdgeWearEngineClient : WearEngineClient {
        var sendHandler: (ByteArray, (Boolean, Int?) -> Unit) -> HuaweiResult<Unit> =
            { _, _ -> HuaweiResult.Success(Unit) }
        val sentPayloads = mutableListOf<ByteArray>()

        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5-edge", "Huawei Watch Fit 5", batteryPct = 80))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> = HuaweiResult.Success(Unit)
        override fun unregisterReceiver() = Unit
        override fun sendP2pMessage(
            wirePayload: ByteArray,
            onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
        ): HuaweiResult<Unit> {
            sentPayloads += wirePayload.copyOf()
            return sendHandler(wirePayload, onResult)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() = Unit
    }

    @Test
    fun rejectsSendWhenDisconnectedClearsLastErrorOnReleaseAndKeepsStuckConsistentOnPing() {
        val client = EdgeWearEngineClient()
        val adapter = WearEngineAdapter(client)
        adapter.setSessionActive(true)

        // Not connected yet -> MUST NOT send to WearEngineClient
        val unconn = adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), nowMs = 1_000L)
        assertEquals(HuaweiErrorCode.BLE_LINK_LOST, (unconn as HuaweiResult.Failure).code)
        assertEquals(0, client.sentPayloads.size)

        // Connect and trigger 3 stalls -> HUAWEI_UPDATING_STUCK
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        var t = 2_000L
        repeat(SingleInFlightQueue.STUCK_FORCE_UNLOCK_THRESHOLD) { i ->
            adapter.sendFrame(HuaweiTxFrame((i + 1).toUByte(), HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), t)
            t += SingleInFlightQueue.FORCE_UNLOCK_MS
            adapter.tick(t)
            t += 100L
        }
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, adapter.lastErrorCode())

        // Foreground ping while stuck must NOT clear lastError while queue is still stuck
        val pingWhileStuck = adapter.pingForeground(isDashboardInForeground = true)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (pingWhileStuck as HuaweiResult.Failure).code)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, adapter.lastErrorCode())

        // releaseConnection clears stale lastError
        adapter.releaseConnection()
        assertNull(adapter.lastErrorCode())
    }

    @Test
    fun asyncAndSyncUpdatingStuckHaltsDrainAndStrandedQueueRecoversOnTick() {
        val client = EdgeWearEngineClient()
        val callbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        client.sendHandler = { _, onResult ->
            callbacks += onResult
            HuaweiResult.Success(Unit)
        }
        val adapter = WearEngineAdapter(client)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        // Frame 1 in-flight, Frame 2 queued -> async SDK_ERR_UPDATING_STUCK (206) MUST stop draining Frame 2
        adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), nowMs = 1_000L)
        adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), nowMs = 1_100L)
        assertEquals(1, client.sentPayloads.size)

        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_UPDATING_STUCK)
        assertEquals(1, client.sentPayloads.size)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, adapter.lastErrorCode())

        val blocked = adapter.sendFrame(HuaweiTxFrame(3u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(3)), nowMs = 1_200L)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (blocked as HuaweiResult.Failure).code)

        adapter.clearSession()

        // Synchronous error callback (206) must return Failure directly from sendFrame
        client.sendHandler = { _, onResult ->
            onResult(false, WearEngineAdapter.SDK_ERR_UPDATING_STUCK)
            HuaweiResult.Success(Unit)
        }
        val syncStuck = adapter.sendFrame(HuaweiTxFrame(4u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(4)), nowMs = 2_000L)
        assertTrue("Expected Failure on sync SDK 206, got $syncStuck", syncStuck is HuaweiResult.Failure)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (syncStuck as HuaweiResult.Failure).code)

        // Stranded queue recovery after transient immediate dispatch Failure
        adapter.clearSession()
        client.sentPayloads.clear()
        callbacks.clear()
        var callNum = 0
        client.sendHandler = { _, onResult ->
            callNum++
            when (callNum) {
                1 -> { callbacks += onResult; HuaweiResult.Success(Unit) }
                2 -> HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "transient")
                else -> { onResult(true, null); HuaweiResult.Success(Unit) }
            }
        }
        adapter.sendFrame(HuaweiTxFrame(10u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(10)), nowMs = 3_000L)
        adapter.sendFrame(HuaweiTxFrame(11u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(11)), nowMs = 3_050L)
        adapter.sendFrame(HuaweiTxFrame(12u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(12)), nowMs = 3_060L)
        callbacks.removeAt(0).invoke(true, null)
        assertEquals(2, client.sentPayloads.size)
        assertTrue(adapter.tick(nowMs = 3_200L) is HuaweiResult.Success)
        assertEquals(3, client.sentPayloads.size)

        // Clock rollback does not stall Force-Unlock 1500ms
        client.sendHandler = { _, _ -> HuaweiResult.Success(Unit) }
        adapter.sendFrame(HuaweiTxFrame(13u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(13)), nowMs = 50_000L)
        assertEquals(false, (adapter.tick(nowMs = 10_000L) as HuaweiResult.Success).value)
        assertEquals(false, (adapter.tick(nowMs = 11_499L) as HuaweiResult.Success).value)
        assertEquals(true, (adapter.tick(nowMs = 11_500L) as HuaweiResult.Success).value)
    }
}
