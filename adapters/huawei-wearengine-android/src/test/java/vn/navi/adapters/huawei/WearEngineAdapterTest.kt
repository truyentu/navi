package vn.navi.adapters.huawei

import java.util.Base64
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WearEngineAdapterTest {

    private class FakeWearEngineClient : WearEngineClient {
        var companionInstalled: Boolean = true
        var deviceResult: HuaweiResult<HuaweiWatchDevice> = HuaweiResult.Success(
            HuaweiWatchDevice("fit5-01", "Huawei Watch Fit 5", batteryPct = 78, watchAppInstalled = true, isUpdatingScreen = false),
        )
        var sendImmediateResult: HuaweiResult<Unit> = HuaweiResult.Success(Unit)
        var autoCompleteSuccess: Boolean = false
        var autoCompleteErrorCode: Int? = null
        var pingCalls: Int = 0
        var releaseCalls: Int = 0
        var receiver: ((ByteArray) -> Unit)? = null
        val sentPayloads = mutableListOf<ByteArray>()
        val pendingCallbacks = mutableListOf<(Boolean, Int?) -> Unit>()

        override fun isCompanionInstalled(): Boolean = companionInstalled
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> = deviceResult
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
            receiver = onBytes
            return HuaweiResult.Success(Unit)
        }

        override fun unregisterReceiver() {
            receiver = null
        }

        override fun sendP2pMessage(
            wirePayload: ByteArray,
            onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
        ): HuaweiResult<Unit> {
            if (sendImmediateResult is HuaweiResult.Failure) return sendImmediateResult
            sentPayloads += wirePayload.copyOf()
            if (autoCompleteSuccess) {
                onResult(true, null)
            } else if (autoCompleteErrorCode != null) {
                onResult(false, autoCompleteErrorCode)
            } else {
                pendingCallbacks += onResult
            }
            return HuaweiResult.Success(Unit)
        }

        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> {
            pingCalls++
            return deviceResult
        }

        override fun release() {
            releaseCalls++
        }
    }

    @Test
    fun detectsUpdatingStuckAndWearEngineErrorsAndForbidsFileTransferDuringNavigation() {
        val client = FakeWearEngineClient()
        val adapter = WearEngineAdapter(client)

        client.deviceResult = HuaweiResult.Success(
            HuaweiWatchDevice("fit5-01", "Watch Fit 5", batteryPct = 70, watchAppInstalled = true, isUpdatingScreen = true),
        )
        val stuck = adapter.connect {}
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (stuck as HuaweiResult.Failure).code)

        client.deviceResult = HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "we-code-9")
        val err = adapter.connect {}
        assertEquals(HuaweiErrorCode.HUAWEI_WE_ERROR, (err as HuaweiResult.Failure).code)

        client.deviceResult = HuaweiResult.Success(HuaweiWatchDevice("fit5-01", "Watch Fit 5", batteryPct = 70))
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        val blocked = adapter.requestFileTransferDuringNavigation("map_tile.png", 2_048)
        assertEquals(HuaweiErrorCode.HUAWEI_WE_ERROR, (blocked as HuaweiResult.Failure).code)
        assertEquals(1, adapter.blockedFileTransferAttempts())
        assertEquals(0, client.sentPayloads.size)
    }

    @Test
    fun encodesBase64Under1KbBudgetDecodesInboundFramesAndRejectsOversizedPayload() {
        val client = FakeWearEngineClient().apply { autoCompleteSuccess = true }
        val adapter = WearEngineAdapter(client, encoding = HuaweiPayloadEncoding.BASE64_WRAP)
        val received = mutableListOf<ByteArray>()
        assertTrue(adapter.connect { received += it } is HuaweiResult.Success)
        adapter.setSessionActive(true)

        val raw = byteArrayOf(0xA1.toByte(), 0x02, 0x01, 0x00, 0x77)
        val ok = adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P1_LATEST_TELEMETRY, raw), nowMs = 1_000L)
        assertTrue(ok is HuaweiResult.Success && ok.value.dispatched)
        assertEquals(1, client.sentPayloads.size)
        assertTrue(client.sentPayloads.first().size <= WearEngineAdapter.MAX_BASE64_BYTES)
        assertTrue(raw.contentEquals(Base64.getDecoder().decode(String(client.sentPayloads.first(), Charsets.UTF_8))))

        // Oversized payload (> 768 raw bytes -> > 1024 Base64 chars) rejected cleanly
        val huge = ByteArray(900) { 0x11 }
        val tooLarge = adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P2_PREEMPTIBLE_MAP, huge), nowMs = 1_100L)
        assertEquals(HuaweiErrorCode.HUAWEI_WE_ERROR, (tooLarge as HuaweiResult.Failure).code)

        // Inbound valid Base64 watch frame decoded; malformed Base64 safely ignored with error state
        val watchEvent = byteArrayOf(0xA1.toByte(), 0x05, 0x02, 0x00, 0x01, 0x00, 0x09, 0, 0, 0, 0, 80, 55, 0x22)
        client.receiver?.invoke(Base64.getEncoder().encode(watchEvent))
        assertEquals(1, received.size)
        assertTrue(watchEvent.contentEquals(received.first()))

        client.receiver?.invoke("%%%not-base64%%%".toByteArray())
        assertEquals(1, received.size)
        assertEquals(HuaweiErrorCode.INVALID_UWP_FRAME, adapter.lastErrorCode())
    }

    @Test
    fun enforcesZeroSpamIdleSilenceForegroundOnlyPingAnd1500msStuckEscalation() {
        val client = FakeWearEngineClient()
        val adapter = WearEngineAdapter(client)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(false)

        val idle = adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(1, 2)), nowMs = 1_000L)
        assertTrue(idle is HuaweiResult.Success && idle.value.droppedDueToIdle)
        assertEquals(0, client.sentPayloads.size)

        val bgPing = adapter.pingForeground(isDashboardInForeground = false)
        assertTrue(bgPing is HuaweiResult.Success && bgPing.value == null)
        assertEquals(0, client.pingCalls)

        val fgPing = adapter.pingForeground(isDashboardInForeground = true)
        assertTrue(fgPing is HuaweiResult.Success && fgPing.value != null)
        assertEquals(1, client.pingCalls)

        // Active session with repeated 1500ms stalls -> HUAWEI_UPDATING_STUCK
        adapter.setSessionActive(true)
        var t = 10_000L
        repeat(SingleInFlightQueue.STUCK_FORCE_UNLOCK_THRESHOLD - 1) { idx ->
            adapter.sendFrame(HuaweiTxFrame((idx + 1).toUByte(), HuaweiTxPriority.P0_CRITICAL, byteArrayOf(0x06)), t)
            t += SingleInFlightQueue.FORCE_UNLOCK_MS
            val tickRes = adapter.tick(t)
            assertTrue(tickRes is HuaweiResult.Success && tickRes.value)
        }
        adapter.sendFrame(HuaweiTxFrame(9u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(0x06)), t + 100L)
        val stuckRes = adapter.tick(t + 100L + SingleInFlightQueue.FORCE_UNLOCK_MS)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (stuckRes as HuaweiResult.Failure).code)

        // Fail-closed until clearSession() is invoked
        val blockedWhileStuck = adapter.sendFrame(HuaweiTxFrame(10u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(0x06)), t + 2_000L)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (blockedWhileStuck as HuaweiResult.Failure).code)

        adapter.clearSession()
        assertTrue(adapter.sendFrame(HuaweiTxFrame(11u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(0x06)), t + 2_100L) is HuaweiResult.Success)

        adapter.releaseConnection()
        assertFalse(adapter.isTransferring())
        assertNull(client.receiver)
        assertEquals(1, client.releaseCalls)
    }

    @Test
    fun asyncCallbackUsesLiveClockSoQueuedFrameDoesNotPrematurelyForceUnlock() {
        var fakeNow = 1_000L
        val delivered = mutableListOf<UByte>()
        val client = FakeWearEngineClient()
        val adapter = WearEngineAdapter(
            client = client,
            clockMs = { fakeNow },
            onFrameDelivered = { seq, _ -> delivered += seq },
        )
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), fakeNow)
        adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_200L)

        // Frame 1 completes asynchronously 1000ms later -> Frame 2 starts at t=2000ms, NOT t=1000ms
        fakeNow = 2_000L
        client.pendingCallbacks.removeAt(0).invoke(true, null)
        assertEquals(listOf(1.toUByte()), delivered)
        assertEquals(2, client.sentPayloads.size)

        // At t=3499ms (1499ms after Frame 2 started), Frame 2 MUST NOT force-unlock yet
        fakeNow = 3_499L
        val notYet = adapter.tick(fakeNow) as HuaweiResult.Success
        assertFalse(notYet.value)
        assertTrue(adapter.isTransferring())

        // At t=3500ms (1500ms after Frame 2 started), Force-Unlock triggers cleanly
        fakeNow = 3_500L
        val unlocked = adapter.tick(fakeNow) as HuaweiResult.Success
        assertTrue(unlocked.value)
        assertFalse(adapter.isTransferring())
    }
}
