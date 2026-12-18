package vn.navi.adapters.huawei

import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WearEngineSoakTest {

    @Test
    fun soak3600TicksAt1To2MsgPerSecWithStallsAnd8HourIdleSilenceRemainsDeadlockFree() {
        var sentCount = 0
        var lastCallback: ((Boolean, Int?) -> Unit)? = null
        var inboundReceiver: ((ByteArray) -> Unit)? = null
        val client = object : WearEngineClient {
            override fun isCompanionInstalled(): Boolean = true
            override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
                HuaweiResult.Success(HuaweiWatchDevice("fit5-soak", "Watch Fit 5", 82))

            override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
                inboundReceiver = onBytes
                return HuaweiResult.Success(Unit)
            }
            override fun unregisterReceiver() { inboundReceiver = null }
            override fun sendP2pMessage(
                wirePayload: ByteArray,
                onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
            ): HuaweiResult<Unit> {
                assertTrue("Base64 payload exceeded 1KB", wirePayload.size <= WearEngineAdapter.MAX_BASE64_BYTES)
                sentCount++
                lastCallback = onResult
                return HuaweiResult.Success(Unit)
            }

            override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
            override fun release() { inboundReceiver = null }
        }

        val adapter = WearEngineAdapter(client, encoding = HuaweiPayloadEncoding.BASE64_WRAP)
        var rxDecodedCount = 0
        assertTrue(adapter.connect { rxDecodedCount++ } is HuaweiResult.Success)
        adapter.setSessionActive(true)

        var nowMs = 1_000L
        var injectedStalls = 0
        for (tick in 1..3_600) {
            nowMs += 500L // 2 msg/s peak cadence
            val seq = (tick and 0xFF).toUByte()
            val p1 = adapter.sendFrame(
                HuaweiTxFrame(seq, HuaweiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0xA1.toByte(), 0x02, seq.toByte(), 0x01)),
                nowMs,
            )
            assertTrue("tick $tick P1 failed: $p1", p1 is HuaweiResult.Success)
            if (tick % 120 == 0) {
                // Single dropped WearEngine callback -> recovered cleanly at 1500ms
                injectedStalls++
                nowMs += SingleInFlightQueue.FORCE_UNLOCK_MS
                val recovered = adapter.tick(nowMs)
                assertTrue(recovered is HuaweiResult.Success && recovered.value)
            } else {
                lastCallback?.invoke(true, null)
            }
            if (tick % 30 == 0) {
                val p2 = adapter.sendFrame(
                    HuaweiTxFrame(((tick + 64) and 0xFF).toUByte(), HuaweiTxPriority.P2_PREEMPTIBLE_MAP, ByteArray(240) { 0x03 }),
                    nowMs + 50L,
                )
                assertTrue(p2 is HuaweiResult.Success)
                lastCallback?.invoke(true, null)
            }
            if (tick % 40 == 0) {
                val watchBytes = byteArrayOf(0xA1.toByte(), 0x05, seq.toByte(), 0x00, 1, 0, 7, 0, 0, 0, 0, 80, 52, 0x00)
                inboundReceiver?.invoke(Base64.getEncoder().encode(watchBytes))
            }
        }

        assertEquals(injectedStalls, adapter.forceUnlockCount())
        assertEquals(90, rxDecodedCount)
        assertFalse(adapter.isTransferring())
        assertTrue(sentCount >= 3_600)

        // 8 hours (28,800 ticks) of IDLE silence -> strictly 0 packets transmitted
        val countAtEnd = sentCount
        adapter.setSessionActive(false)
        for (idleSec in 1..28_800) {
            nowMs += 1_000L
            val res = adapter.sendFrame(
                HuaweiTxFrame(1u, HuaweiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02)),
                nowMs,
            )
            assertTrue(res is HuaweiResult.Success && res.value.droppedDueToIdle)
        }
        assertEquals(countAtEnd, sentCount)
    }
}
