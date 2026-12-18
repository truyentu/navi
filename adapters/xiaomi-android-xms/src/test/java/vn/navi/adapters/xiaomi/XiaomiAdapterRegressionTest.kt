package vn.navi.adapters.xiaomi

import java.util.concurrent.Callable
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiAdapterRegressionTest {

    private class RegressionCrypto(
        var onShouldYield: (() -> Unit)? = null,
    ) : BleV2CryptoBridge {
        var matchingKeyHex: String? = "00112233445566778899aabbccddeeff"
        override fun startAuth(phoneNonce16: ByteArray): ByteArray = byteArrayOf(1) + phoneNonce16
        override fun verifyStep2Candidates(
            phoneNonce16: ByteArray,
            watchNonce16: ByteArray,
            watchHmac32: ByteArray,
            candidateKeys: List<ByteArray>,
        ): BleV2Step2Match {
            val idx = candidateKeys.indexOfFirst { b -> b.joinToString("") { "%02x".format(it) } == matchingKeyHex }
            return if (idx >= 0) BleV2Step2Match(true, idx) else BleV2Step2Match(false, null)
        }
        override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray = byteArrayOf(3)
        override fun encryptFrame(plaintext: ByteArray): ByteArray = plaintext
        override fun decryptFrame(ciphertext: ByteArray): ByteArray = ciphertext
        override fun shouldYieldIdle(nowMs: ULong): Boolean {
            onShouldYield?.invoke()
            return true
        }
    }

    private class RegressionGatt : BleV2GattClient {
        var writeHandler: (UByte, ByteArray, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { _, _, _ -> XiaomiResult.Success(Unit) }
        val disconnectCalls = AtomicInteger(0)
        override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(
            seq: UByte,
            ciphertext: ByteArray,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> = writeHandler(seq, ciphertext, onAck)
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 16, 80))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() { disconnectCalls.incrementAndGet() }
    }

    private class RegressionXms : XmsTransportClient {
        var sendHandler: (XiaomiTxFrame, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { _, _ -> XiaomiResult.Success(Unit) }
        val sentFrames = mutableListOf<XiaomiTxFrame>()
        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 16, 80))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(
            frame: XiaomiTxFrame,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> {
            sentFrames += frame
            return sendHandler(frame, onAck)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun releaseSession() = Unit
    }

    @Test
    fun failAndDisconnectResetsConnectedAndLinkLostClearsConnectionBothSyncAndAsync() {
        val crypto = RegressionCrypto()
        val gatt = RegressionGatt()
        val adapter = BleV2FallbackAdapter(gatt, crypto)
        val validKey = listOf("00112233445566778899aabbccddeeff")
        val nonce = ByteArray(16) { 1 }

        assertTrue(adapter.connectAndAuthenticate(validKey, nonce) is XiaomiResult.Success)
        assertTrue(adapter.isConnected())

        // Re-auth failure triggers failAndDisconnect -> MUST clear connected/authenticated
        val reauthFail = adapter.connectAndAuthenticate(listOf("ffeeddccbbaa99887766554433221100"), nonce)
        assertEquals(XiaomiErrorCode.BLE_AUTH_KEY_REJECTED, (reauthFail as XiaomiResult.Failure).code)
        assertFalse("failAndDisconnect must reset isConnected()", adapter.isConnected())

        // Reconnect, then async BLE_LINK_LOST on writeEncryptedFrame -> MUST clear connected
        assertTrue(adapter.connectAndAuthenticate(validKey, nonce) is XiaomiResult.Success)
        var asyncAck: ((UByte, Boolean, XiaomiErrorCode?) -> Unit)? = null
        gatt.writeHandler = { _, _, onAck -> asyncAck = onAck; XiaomiResult.Success(Unit) }
        adapter.setSessionActive(true)
        assertTrue(adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L) is XiaomiResult.Success)
        asyncAck!!.invoke(1u, false, XiaomiErrorCode.BLE_LINK_LOST)
        assertFalse("Async BLE_LINK_LOST must clear isConnected()", adapter.isConnected())

        // Reconnect, then sync BLE_LINK_LOST -> MUST clear connected
        assertTrue(adapter.connectAndAuthenticate(validKey, nonce) is XiaomiResult.Success)
        gatt.writeHandler = { _, _, _ -> XiaomiResult.Failure(XiaomiErrorCode.BLE_LINK_LOST, "gatt-dead") }
        adapter.setSessionActive(true)
        val syncFail = adapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), 2_000L)
        assertEquals(XiaomiErrorCode.BLE_LINK_LOST, (syncFail as XiaomiResult.Failure).code)
        assertFalse("Sync BLE_LINK_LOST must clear isConnected()", adapter.isConnected())
    }

    @Test
    fun transportRuntimeExceptionsNeverLeakIsTransferringAndMapCleanly() {
        val xms = RegressionXms()
        val xmsAdapter = XmsWearableAdapter(xms)
        xmsAdapter.setSessionActive(true)

        xms.sendHandler = { _, _ -> throw SecurityException("BLUETOOTH_CONNECT revoked") }
        val secFail = xmsAdapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        assertEquals(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, (secFail as XiaomiResult.Failure).code)
        assertFalse("SecurityException must not leak isTransferring", xmsAdapter.isTransferring())

        xms.sendHandler = { _, _ -> throw IllegalStateException("remote binder died") }
        val rtFail = xmsAdapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_100L)
        assertEquals(XiaomiErrorCode.BLE_LINK_LOST, (rtFail as XiaomiResult.Failure).code)
        assertFalse("RuntimeException must not leak isTransferring", xmsAdapter.isTransferring())

        // Subsequent normal frame succeeds cleanly
        xms.sendHandler = { frame, onAck -> onAck(frame.seq, true, null); XiaomiResult.Success(Unit) }
        assertTrue(xmsAdapter.sendFrame(XiaomiTxFrame(3u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(3)), 1_200L) is XiaomiResult.Success)
        assertFalse(xmsAdapter.isTransferring())
    }

    @Test
    fun authKeyFilterIgnoresSpacelessSeparatorsAndUnrelatedTokensWhileDetectingMaskedKeys() {
        val noise = listOf(
            "********************",
            "===***===",
            "---debug***---",
            "access_token=****",
            "refresh_token: ********",
            "service_token=redacted",
            "device_token=****",
            """{"access_token":"****","refresh_token":"****","service_token":"***","device_token":"***"}""",
        )
        assertEquals(AuthKeyFilterResult.NoValidCandidates, XiaomiAuthKeyFilter.extractCandidates(noise))

        val bareMasked = XiaomiAuthKeyFilter.extractCandidates(listOf("00112233****8899aabb****ddeeff"))
        assertTrue("Bare partially-masked hex must be MaskedDetected", bareMasked is AuthKeyFilterResult.MaskedDetected)

        val prefixedValid = XiaomiAuthKeyFilter.extractCandidates(listOf("ble_auth_key=00112233445566778899aabbccddeeff"))
        assertTrue(prefixedValid is AuthKeyFilterResult.ValidCandidates && prefixedValid.keys.size == 1)
    }

    @Test
    fun xmsOnAckReceivedFailureHaltsDrainWithoutSendingNextQueuedFrame() {
        val xms = RegressionXms()
        val adapter = XmsWearableAdapter(xms)
        adapter.setSessionActive(true)
        adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        adapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_050L)
        assertEquals(1, xms.sentFrames.size)

        adapter.onAckReceived(seq = 1u, success = false, nowMs = 1_100L, error = XiaomiErrorCode.BLE_LINK_LOST)
        assertFalse(adapter.isTransferring())
        assertEquals("Failed ACK must not drain next queued frame", 1, xms.sentFrames.size)
        assertEquals(XiaomiErrorCode.BLE_LINK_LOST, adapter.lastErrorCode())
    }

    @Test
    fun checkAutoYieldDoesNotHoldLockAcrossCryptoAndHandlesConcurrentSetSessionActiveAndCrossThreadAck() {
        val probePool = Executors.newSingleThreadExecutor()
        val stressPool = Executors.newFixedThreadPool(4)
        try {
            // 1. Deterministic lock-nesting check: crypto.shouldYieldIdle must NOT run under adapter lock
            val crypto = RegressionCrypto()
            val gatt = RegressionGatt()
            val adapter = BleV2FallbackAdapter(gatt, crypto)
            val lockProbeFailed = AtomicInteger(0)
            crypto.onShouldYield = {
                try {
                    probePool.submit(Callable { adapter.isConnected() }).get(1, TimeUnit.SECONDS)
                } catch (_: Exception) {
                    lockProbeFailed.incrementAndGet()
                }
            }
            assertTrue(adapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }) is XiaomiResult.Success)
            adapter.markTripIdle(nowMs = 10_000L)
            assertTrue(adapter.checkAutoYieldIdle(nowMs = 40_000L))
            assertEquals("crypto.shouldYieldIdle must not run under BleV2FallbackAdapter lock", 0, lockProbeFailed.get())
            assertFalse(adapter.isConnected())

            // 2. Multi-threaded race: 2 threads call checkAutoYieldIdle + 1 thread calls setSessionActive(true)
            crypto.onShouldYield = null
            var totalYields = 0
            repeat(120) { round ->
                assertTrue(adapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 2 }) is XiaomiResult.Success)
                adapter.markTripIdle(nowMs = 10_000L)
                val gate = CountDownLatch(1)
                val f1 = stressPool.submit(Callable { gate.await(); adapter.checkAutoYieldIdle(40_000L) })
                val f2 = stressPool.submit(Callable { gate.await(); adapter.checkAutoYieldIdle(40_000L) })
                val f3 = stressPool.submit(Callable { gate.await(); if (round % 2 == 0) adapter.setSessionActive(true); true })
                gate.countDown()
                val y1 = f1.get(3, TimeUnit.SECONDS)
                val y2 = f2.get(3, TimeUnit.SECONDS)
                f3.get(3, TimeUnit.SECONDS)
                val trueCount = (if (y1) 1 else 0) + (if (y2) 1 else 0)
                assertTrue("At most one concurrent checkAutoYieldIdle may yield, got $trueCount", trueCount <= 1)
                totalYields += trueCount
                if (trueCount == 1) {
                    assertFalse(adapter.isConnected())
                } else {
                    adapter.yieldToCompanionNow()
                    totalYields++
                }
            }
            assertEquals(totalYields, adapter.yieldCount() - 1)
            assertEquals(adapter.yieldCount(), gatt.disconnectCalls.get())

            // 3. Cross-thread async ACK while writeEncryptedFrame executes does not confuse sync/async state
            assertTrue(adapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 3 }) is XiaomiResult.Success)
            val ackDelivered = CountDownLatch(2)
            val deliveredSeqs = mutableListOf<UByte>()
            val asyncAdapter = BleV2FallbackAdapter(
                gatt = gatt,
                crypto = crypto,
                onFrameDelivered = { seq, _ -> synchronized(deliveredSeqs) { deliveredSeqs += seq }; ackDelivered.countDown() },
            )
            assertTrue(asyncAdapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 4 }) is XiaomiResult.Success)
            asyncAdapter.setSessionActive(true)
            gatt.writeHandler = { seq, _, onAck ->
                val done = CountDownLatch(1)
                stressPool.execute {
                    onAck(seq, true, null)
                    done.countDown()
                }
                done.await(2, TimeUnit.SECONDS)
                XiaomiResult.Success(Unit)
            }
            assertTrue(asyncAdapter.sendFrame(XiaomiTxFrame(10u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L) is XiaomiResult.Success)
            assertTrue(asyncAdapter.sendFrame(XiaomiTxFrame(11u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), 1_100L) is XiaomiResult.Success)
            assertTrue(ackDelivered.await(3, TimeUnit.SECONDS))
            assertEquals(listOf(10.toUByte(), 11.toUByte()), deliveredSeqs)
            assertFalse(asyncAdapter.isTransferring())
        } finally {
            probePool.shutdownNow()
            stressPool.shutdownNow()
        }
    }
}
