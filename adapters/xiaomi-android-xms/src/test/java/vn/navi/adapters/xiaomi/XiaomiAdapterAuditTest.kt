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

class XiaomiAdapterAuditTest {

    private class AuditCrypto(
        var onShouldYield: (() -> Unit)? = null,
    ) : BleV2CryptoBridge {
        override fun startAuth(phoneNonce16: ByteArray): ByteArray = byteArrayOf(1) + phoneNonce16
        override fun verifyStep2Candidates(
            phoneNonce16: ByteArray,
            watchNonce16: ByteArray,
            watchHmac32: ByteArray,
            candidateKeys: List<ByteArray>,
        ): BleV2Step2Match = BleV2Step2Match(candidateKeys.isNotEmpty(), if (candidateKeys.isNotEmpty()) 0 else null)

        override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray = byteArrayOf(3)
        override fun encryptFrame(plaintext: ByteArray): ByteArray = plaintext
        override fun decryptFrame(ciphertext: ByteArray): ByteArray = ciphertext
        override fun shouldYieldIdle(nowMs: ULong): Boolean {
            onShouldYield?.invoke()
            return true
        }
    }

    private class AuditGatt : BleV2GattClient {
        var connectResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var writeHandler: (UByte, ByteArray, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { _, _, _ -> XiaomiResult.Success(Unit) }
        val disconnectCalls = AtomicInteger(0)

        override fun connect(): XiaomiResult<Unit> = connectResult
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

    private class AuditXms : XmsTransportClient {
        var sendHandler: (XiaomiTxFrame, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { _, _ -> XiaomiResult.Success(Unit) }

        override fun installedCompanionPackages(): Set<String> = setOf("com.xiaomi.wearable")
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9", 16, 80))

        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(
            frame: XiaomiTxFrame,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> = sendHandler(frame, onAck)

        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun releaseSession() = Unit
    }

    @Test
    fun checkAutoYieldRaceWithConnectAndAuthenticateNeverKillsNewConnectionOrScheduler() {
        val pool = Executors.newFixedThreadPool(2)
        try {
            val enteredYieldWindow = CountDownLatch(1)
            val allowYieldFinish = CountDownLatch(1)
            val crypto = AuditCrypto()
            val gatt = AuditGatt()
            val adapter = BleV2FallbackAdapter(gatt, crypto)
            val key = listOf("00112233445566778899aabbccddeeff")
            val nonce = ByteArray(16) { 1 }

            assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
            adapter.markTripIdle(nowMs = 10_000L)

            // Pause Thread 1 right after checkAutoYieldIdle releases lock, before disconnectAndYield()
            crypto.onShouldYield = {
                enteredYieldWindow.countDown()
                allowYieldFinish.await(3, TimeUnit.SECONDS)
            }
            val yieldFuture = pool.submit(Callable { adapter.checkAutoYieldIdle(nowMs = 40_000L) })
            assertTrue(enteredYieldWindow.await(2, TimeUnit.SECONDS))

            // Thread 2 re-authenticates and begins an active in-flight frame on the NEW epoch
            crypto.onShouldYield = null
            assertTrue(adapter.connectAndAuthenticate(key, ByteArray(16) { 2 }) is XiaomiResult.Success)
            adapter.setSessionActive(true)
            assertTrue(
                adapter.sendFrame(XiaomiTxFrame(7u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), nowMs = 40_100L) is
                    XiaomiResult.Success,
            )
            assertTrue(adapter.isTransferring())

            // Release Thread 1: stale auto-yield MUST NOT reset new scheduler or call disconnectAndYield()
            allowYieldFinish.countDown()
            assertTrue(yieldFuture.get(3, TimeUnit.SECONDS))
            assertEquals("Stale auto-yield must not disconnect newer connection", 0, gatt.disconnectCalls.get())
            assertTrue("Newer connection must stay connected", adapter.isConnected())
            assertTrue("Newer session in-flight transfer must not be wiped", adapter.isTransferring())
        } finally {
            pool.shutdownNow()
        }
    }

    @Test
    fun sessionLossErrorsClearConnectedAndRemainingIdleAnchorsOnlyOnce() {
        val crypto = AuditCrypto()
        val gatt = AuditGatt()
        val adapter = BleV2FallbackAdapter(gatt, crypto)
        val key = listOf("00112233445566778899aabbccddeeff")
        val nonce = ByteArray(16) { 1 }

        // BLE_SESSION_HELD_BY_COMPANION during TX must clear isConnected()
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        adapter.setSessionActive(true)
        gatt.writeHandler = { _, _, _ -> XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "mi-fitness") }
        assertEquals(
            XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION,
            (adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L) as XiaomiResult.Failure).code,
        )
        assertFalse("BLE_SESSION_HELD_BY_COMPANION must clear isConnected()", adapter.isConnected())

        // SecurityException (OEM_ASSOCIATED_LAUNCH_DENIED) during TX must clear isConnected()
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        adapter.setSessionActive(true)
        gatt.writeHandler = { _, _, _ -> throw SecurityException("BLUETOOTH_CONNECT revoked") }
        assertEquals(
            XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED,
            (adapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), 2_000L) as XiaomiResult.Failure).code,
        )
        assertFalse("OEM_ASSOCIATED_LAUNCH_DENIED must clear isConnected()", adapter.isConnected())

        // Re-auth failing at gatt.connect() with BLE_SESSION_HELD_BY_COMPANION must clear prior isConnected()
        gatt.writeHandler = { _, _, _ -> XiaomiResult.Success(Unit) }
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        gatt.connectResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "busy")
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Failure)
        assertFalse("Failed re-auth gatt.connect() must not leave stale isConnected()", adapter.isConnected())

        // remainingIdleYieldMs anchors null idleSinceMs so yield fires at 30s (not 60s)
        gatt.connectResult = XiaomiResult.Success(Unit)
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        assertEquals(BleV2FallbackAdapter.AUTO_YIELD_IDLE_MS, adapter.remainingIdleYieldMs(10_000L))
        assertTrue("Expected yield at +30_000ms after remainingIdleYieldMs anchored null", adapter.checkAutoYieldIdle(40_000L))

        // A delayed timer read cannot move the start of this idle period backwards.
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        adapter.markTripIdle(200_000L)
        assertEquals(BleV2FallbackAdapter.AUTO_YIELD_IDLE_MS, adapter.remainingIdleYieldMs(50_000L))
        assertEquals(29_999L, adapter.remainingIdleYieldMs(200_001L))
        assertFalse(adapter.checkAutoYieldIdle(229_999L))
        assertTrue(adapter.isConnected())
        assertTrue(adapter.checkAutoYieldIdle(230_000L))
        assertFalse(adapter.checkAutoYieldIdle(230_001L))
    }

    @Test
    fun authKeyFilterRejectsDateBannersAndSyncNackPlusFailureReportsErrorOnce() {
        val bannerNoise = listOf(
            "***2026-12-18***",
            "---12:34***---",
            "***01***",
            "---2026***---",
        )
        assertEquals(
            "Date/separator banners must not trigger BLE_AUTH_KEY_MASKED",
            AuthKeyFilterResult.NoValidCandidates,
            XiaomiAuthKeyFilter.extractCandidates(bannerNoise),
        )
        assertTrue(XiaomiAuthKeyFilter.extractCandidates(listOf("************ef01")) is AuthKeyFilterResult.MaskedDetected)
        assertTrue(XiaomiAuthKeyFilter.extractCandidates(listOf("a1b2****ef01")) is AuthKeyFilterResult.MaskedDetected)

        val xms = AuditXms()
        val errorCount = AtomicInteger(0)
        val adapter = XmsWearableAdapter(xms, onTransportError = { errorCount.incrementAndGet() })
        adapter.setSessionActive(true)
        xms.sendHandler = { frame, onAck ->
            onAck(frame.seq, false, XiaomiErrorCode.BLE_LINK_LOST)
            XiaomiResult.Failure(XiaomiErrorCode.BLE_LINK_LOST, "both-sync-nack-and-failure")
        }
        val res = adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), 1_000L)
        assertEquals(XiaomiErrorCode.BLE_LINK_LOST, (res as XiaomiResult.Failure).code)
        assertEquals("Sync NACK + Failure must invoke onTransportError once", 1, errorCount.get())
    }
}
