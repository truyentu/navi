package vn.navi.adapters.huawei

import java.util.Base64
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class WearEngineRegressionTest {

    private class RegressionWearEngineClient : WearEngineClient {
        var sendHandler: (ByteArray, (Boolean, Int?) -> Unit) -> HuaweiResult<Unit> =
            { _, _ -> HuaweiResult.Success(Unit) }
        var receiver: ((ByteArray) -> Unit)? = null
        val sentPayloads = mutableListOf<ByteArray>()
        override fun isCompanionInstalled(): Boolean = true
        override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> =
            HuaweiResult.Success(HuaweiWatchDevice("fit5-reg", "Huawei Watch Fit 5", batteryPct = 80))
        override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
            receiver = onBytes
            return HuaweiResult.Success(Unit)
        }
        override fun unregisterReceiver() { receiver = null }
        override fun sendP2pMessage(
            wirePayload: ByteArray,
            onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
        ): HuaweiResult<Unit> {
            sentPayloads += wirePayload.copyOf()
            return sendHandler(wirePayload, onResult)
        }
        override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()
        override fun release() { receiver = null }
    }

    @Test
    fun fullP0QueuePlus1500msForceUnlockDispatchesHeadWithoutQueueFullDeadlock() {
        val client = RegressionWearEngineClient()
        val callbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        client.sendHandler = { _, cb -> callbacks += cb; HuaweiResult.Success(Unit) }
        val adapter = WearEngineAdapter(client, encoding = HuaweiPayloadEncoding.RAW_BINARY)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        // Frame 1 in-flight, frames 2..9 fill bounded p0Queue (8 frames)
        assertTrue(adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L) is HuaweiResult.Success)
        for (seq in 2..9) {
            val q = adapter.sendFrame(HuaweiTxFrame(seq.toUByte(), HuaweiTxPriority.P0_CRITICAL, byteArrayOf(seq.toByte())), 1_050L)
            assertTrue("seq $seq should queue cleanly", q is HuaweiResult.Success && q.value.queued)
        }

        // At 1_000 + 1_500ms, frame 10 arrives -> MUST force-unlock and dispatch head (seq 2) instead of BLE_QUEUE_FULL deadlock
        val res = adapter.sendFrame(HuaweiTxFrame(10u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(10)), 2_500L)
        assertTrue("Expected Success after atomic Force-Unlock, got $res", res is HuaweiResult.Success)
        assertTrue((res as HuaweiResult.Success).value.dispatched)
        assertTrue(res.value.forceUnlocked)
        assertTrue(adapter.isTransferring())
        assertEquals(2, client.sentPayloads.size)
        assertEquals(2.toByte(), client.sentPayloads[1][0])

        // Complete all remaining queued P0 frames (seq 2..10) in strict FIFO order
        callbacks.removeAt(0) // drop stalled callback for seq 1
        while (callbacks.isNotEmpty()) {
            callbacks.removeAt(0).invoke(true, null)
        }
        assertFalse(adapter.isTransferring())
        assertEquals((1..10).map { it.toByte() }, client.sentPayloads.map { it[0] })
    }

    @Test
    fun sdk7AndSdk5ClearConnectedDeviceAndStopAsyncDrain() {
        val client = RegressionWearEngineClient()
        val callbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        client.sendHandler = { _, cb -> callbacks += cb; HuaweiResult.Success(Unit) }
        val adapter = WearEngineAdapter(client)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        // Async SDK 7 (BLE_LINK_LOST) clears connectedDevice and halts drain of queued frame 2
        adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_050L)
        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_NO_DEVICE_OR_DISCONNECTED)
        assertNull("SDK 7 must clear connectedDevice", adapter.connectedDevice())
        assertEquals("SDK 7 must halt async drain", 1, client.sentPayloads.size)

        // Reconnect -> Async SDK 5 (OEM_ASSOCIATED_LAUNCH_DENIED) clears connectedDevice and halts drain
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.clearSession()
        adapter.sendFrame(HuaweiTxFrame(3u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(3)), 2_000L)
        adapter.sendFrame(HuaweiTxFrame(4u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(4)), 2_050L)
        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_SECURITY_DENIED)
        assertNull("SDK 5 must clear connectedDevice", adapter.connectedDevice())
        assertEquals("SDK 5 must halt async drain", 2, client.sentPayloads.size)

        // Reconnect -> Sync BLE_LINK_LOST clears connectedDevice
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.clearSession()
        client.sendHandler = { _, _ -> HuaweiResult.Failure(HuaweiErrorCode.BLE_LINK_LOST, "link-down") }
        val syncLost = adapter.sendFrame(HuaweiTxFrame(5u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(5)), 3_000L)
        assertEquals(HuaweiErrorCode.BLE_LINK_LOST, (syncLost as HuaweiResult.Failure).code)
        assertNull("Sync BLE_LINK_LOST must clear connectedDevice", adapter.connectedDevice())
    }

    @Test
    fun pingForegroundAfterReleaseDoesNotClaimConnectedWithoutReceiver() {
        val client = RegressionWearEngineClient()
        val adapter = WearEngineAdapter(client)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.releaseConnection()
        assertNull(client.receiver)
        assertNull(adapter.connectedDevice())

        val ping = adapter.pingForeground(isDashboardInForeground = true)
        assertTrue(ping is HuaweiResult.Success)
        assertNull("pingForeground must not set connectedDevice while receiver is unregistered", adapter.connectedDevice())
    }

    @Test
    fun updatingStuckLatchSurvivesInterveningBase64ErrorUntilClearSession() {
        val client = RegressionWearEngineClient()
        val callbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        client.sendHandler = { _, cb -> callbacks += cb; HuaweiResult.Success(Unit) }
        val adapter = WearEngineAdapter(client, encoding = HuaweiPayloadEncoding.BASE64_WRAP)
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        adapter.setSessionActive(true)

        adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_UPDATING_STUCK)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, adapter.lastErrorCode())

        // Intervening malformed Base64 overwrites lastError, MUST NOT clear updatingStuckLatched
        client.receiver?.invoke("%%%not-valid-base64%%%".toByteArray())
        assertEquals(HuaweiErrorCode.INVALID_UWP_FRAME, adapter.lastErrorCode())

        val blockedSend = adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_200L)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (blockedSend as HuaweiResult.Failure).code)
        val blockedPing = adapter.pingForeground(isDashboardInForeground = true)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (blockedPing as HuaweiResult.Failure).code)

        adapter.clearSession()
        client.sendHandler = { _, cb -> cb(true, null); HuaweiResult.Success(Unit) }
        assertTrue(adapter.sendFrame(HuaweiTxFrame(3u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(3)), 1_400L) is HuaweiResult.Success)
    }

    @Test
    fun transportRuntimeExceptionsNeverLeakTransferAndCodecRejectsBlankBase64AndOversizedRaw() {
        val client = RegressionWearEngineClient()
        val received = mutableListOf<ByteArray>()
        val adapter = WearEngineAdapter(client, encoding = HuaweiPayloadEncoding.BASE64_WRAP)
        assertTrue(adapter.connect { received += it } is HuaweiResult.Success)
        adapter.setSessionActive(true)

        // Blank whitespace-only Base64 MUST fail as INVALID_UWP_FRAME and deliver nothing
        client.receiver?.invoke("   \t\n  ".toByteArray(Charsets.UTF_8))
        assertTrue("Blank Base64 must not deliver empty ByteArray", received.isEmpty())
        assertEquals(HuaweiErrorCode.INVALID_UWP_FRAME, adapter.lastErrorCode())

        // SecurityException maps to OEM_ASSOCIATED_LAUNCH_DENIED, clears connectedDevice & isTransferring
        client.sendHandler = { _, _ -> throw SecurityException("no permission") }
        val sec = adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        assertEquals(HuaweiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, (sec as HuaweiResult.Failure).code)
        assertFalse(adapter.isTransferring())
        assertNull(adapter.connectedDevice())

        // Reconnect -> generic RuntimeException maps to HUAWEI_WE_ERROR and clears isTransferring
        assertTrue(adapter.connect { received += it } is HuaweiResult.Success)
        client.sendHandler = { _, _ -> throw IllegalStateException("remote dead") }
        val rt = adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_100L)
        assertEquals(HuaweiErrorCode.HUAWEI_WE_ERROR, (rt as HuaweiResult.Failure).code)
        assertFalse(adapter.isTransferring())

        // Valid Base64 frame decodes properly
        val valid = byteArrayOf(0xA1.toByte(), 0x05, 0x01, 0x00, 0x00)
        client.receiver?.invoke(Base64.getEncoder().encode(valid))
        assertEquals(1, received.size)

        // RAW_BINARY enforces 1KB payload cap
        val rawClient = RegressionWearEngineClient()
        val rawAdapter = WearEngineAdapter(rawClient, encoding = HuaweiPayloadEncoding.RAW_BINARY)
        assertTrue(rawAdapter.connect {} is HuaweiResult.Success)
        rawAdapter.setSessionActive(true)
        val tooLargeRaw = rawAdapter.sendFrame(
            HuaweiTxFrame(1u, HuaweiTxPriority.P2_PREEMPTIBLE_MAP, ByteArray(WearEngineAdapter.MAX_BASE64_BYTES + 1) { 1 }),
            1_000L,
        )
        assertEquals(HuaweiErrorCode.HUAWEI_WE_ERROR, (tooLargeRaw as HuaweiResult.Failure).code)
    }

    @Test
    fun sdk7AndSdk5ClearReceiverRegisteredAndSyncNackPlusFailureReportsErrorOnce() {
        val client = RegressionWearEngineClient()
        val callbacks = mutableListOf<(Boolean, Int?) -> Unit>()
        var errorCallbacks = 0
        client.sendHandler = { _, cb -> callbacks += cb; HuaweiResult.Success(Unit) }
        val adapter = WearEngineAdapter(client, onTransportError = { errorCallbacks++ })

        assertTrue(adapter.connect {} is HuaweiResult.Success)
        assertTrue(adapter.isReceiverRegistered())
        adapter.setSessionActive(true)

        // Async SDK 7 must clear receiverRegistered so pingForeground does not silently restore without receiver
        adapter.sendFrame(HuaweiTxFrame(1u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_NO_DEVICE_OR_DISCONNECTED)
        assertFalse("SDK 7 must clear isReceiverRegistered()", adapter.isReceiverRegistered())
        assertTrue(adapter.pingForeground(true) is HuaweiResult.Success)
        assertNull("pingForeground after SDK 7 must not restore connectedDevice without re-registering receiver", adapter.connectedDevice())

        // Reconnect -> Async SDK 5 must also clear receiverRegistered
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        assertTrue(adapter.isReceiverRegistered())
        adapter.sendFrame(HuaweiTxFrame(2u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)), 2_000L)
        callbacks.removeAt(0).invoke(false, WearEngineAdapter.SDK_ERR_SECURITY_DENIED)
        assertFalse("SDK 5 must clear isReceiverRegistered()", adapter.isReceiverRegistered())

        // Sync NACK + Failure must invoke onTransportError once
        assertTrue(adapter.connect {} is HuaweiResult.Success)
        errorCallbacks = 0
        client.sendHandler = { _, cb ->
            cb(false, WearEngineAdapter.SDK_ERR_UPDATING_STUCK)
            HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "both")
        }
        val res = adapter.sendFrame(HuaweiTxFrame(3u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(3)), 3_000L)
        assertEquals(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, (res as HuaweiResult.Failure).code)
        assertEquals("Sync callback failure + Failure return must emit onTransportError once", 1, errorCallbacks)
    }

    @Test
    fun concurrentConnectAndReleaseConnectionAreSerializedWithoutOrphanedReceiver() {
        val enteredQuery = CountDownLatch(1)
        val allowQueryFinish = CountDownLatch(1)
        val pool = Executors.newFixedThreadPool(2)
        try {
            val client = object : WearEngineClient {
                @Volatile var receiver: ((ByteArray) -> Unit)? = null
                override fun isCompanionInstalled(): Boolean = true
                override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> {
                    enteredQuery.countDown()
                    allowQueryFinish.await(2, TimeUnit.SECONDS)
                    return HuaweiResult.Success(HuaweiWatchDevice("fit5-c", "Watch Fit 5", 80))
                }
                override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
                    receiver = onBytes; return HuaweiResult.Success(Unit)
                }
                override fun unregisterReceiver() { receiver = null }
                override fun sendP2pMessage(wirePayload: ByteArray, onResult: (Boolean, Int?) -> Unit): HuaweiResult<Unit> =
                    HuaweiResult.Success(Unit)
                override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> =
                    HuaweiResult.Success(HuaweiWatchDevice("fit5-c", "Watch Fit 5", 80))
                override fun release() { receiver = null }
            }
            val adapter = WearEngineAdapter(client)
            val connectFuture = pool.submit { adapter.connect {} }
            assertTrue(enteredQuery.await(2, TimeUnit.SECONDS))
            val releaseFuture = pool.submit { adapter.releaseConnection() }
            Thread.sleep(40L)
            allowQueryFinish.countDown()
            connectFuture.get(3, TimeUnit.SECONDS)
            releaseFuture.get(3, TimeUnit.SECONDS)
            assertNull("Serialized release after connect must leave connectedDevice null", adapter.connectedDevice())
            assertFalse("Serialized release after connect must leave receiverRegistered false", adapter.isReceiverRegistered())
            assertNull("Serialized release after connect must leave client receiver null", client.receiver)
        } finally {
            pool.shutdownNow()
        }
    }
}
