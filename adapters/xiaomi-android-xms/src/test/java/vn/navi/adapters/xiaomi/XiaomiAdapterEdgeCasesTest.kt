package vn.navi.adapters.xiaomi

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiAdapterEdgeCasesTest {

    private class EdgeXmsClient : XmsTransportClient {
        var packages: Set<String> = setOf("com.xiaomi.wearable")
        var preFlight: WatchPreFlightInfo = WatchPreFlightInfo("Band 9", freeStorageMb = 5, batteryPct = 15)
        var sendHandler: (XiaomiTxFrame, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit> =
            { _, _ -> XiaomiResult.Success(Unit) }
        var prepareCalls: Int = 0
        var prepareResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        val sentFrames = mutableListOf<XiaomiTxFrame>()

        override fun installedCompanionPackages(): Set<String> = packages
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> = XiaomiResult.Success(preFlight)
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> {
            prepareCalls++
            return prepareResult
        }
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun sendMessage(
            frame: XiaomiTxFrame,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> {
            sentFrames += frame
            return sendHandler(frame, onAck)
        }
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = XiaomiResult.Success(preFlight)
        override fun releaseSession() = Unit
    }

    private class EdgeBleCrypto : BleV2CryptoBridge {
        var matchingKeyHex: String? = "00112233445566778899aabbccddeeff"
        var alwaysReturnYieldTrue: Boolean = false
        override fun startAuth(phoneNonce16: ByteArray): ByteArray = byteArrayOf(1) + phoneNonce16
        override fun verifyStep2Candidates(
            phoneNonce16: ByteArray,
            watchNonce16: ByteArray,
            watchHmac32: ByteArray,
            candidateKeys: List<ByteArray>,
        ): BleV2Step2Match {
            val idx = candidateKeys.indexOfFirst { bytes ->
                bytes.joinToString("") { "%02x".format(it) } == matchingKeyHex
            }
            return if (idx >= 0) BleV2Step2Match(true, idx) else BleV2Step2Match(false, null)
        }
        override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray = byteArrayOf(3)
        override fun encryptFrame(plaintext: ByteArray): ByteArray = plaintext
        override fun decryptFrame(ciphertext: ByteArray): ByteArray = ciphertext
        override fun shouldYieldIdle(nowMs: ULong): Boolean = alwaysReturnYieldTrue
    }

    private class EdgeBleGatt : BleV2GattClient {
        var uninstallResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var disconnectCalls: Int = 0
        override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
            XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 2 }, ByteArray(32) { 3 }))
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun writeEncryptedFrame(
            seq: UByte,
            ciphertext: ByteArray,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
            XiaomiResult.Success(WatchPreFlightInfo("Band 9 Pro", 10, 50))
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = uninstallResult
        override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
        override fun disconnectAndYield() { disconnectCalls++ }
    }

    @Test
    fun authKeyFilterHandlesMultiFieldLogsBannersMixedStaleMaskedAndSemVerPrefix() {
        val multiValid = XiaomiAuthKeyFilter.extractCandidates(
            listOf("""{"token":"short","authKey":"00112233445566778899aabbccddeeff"}"""),
        )
        assertTrue("Expected ValidCandidates but got $multiValid", multiValid is AuthKeyFilterResult.ValidCandidates)
        assertEquals(1, (multiValid as AuthKeyFilterResult.ValidCandidates).keys.size)

        val multiMasked = XiaomiAuthKeyFilter.extractCandidates(
            listOf("""{"token":"short","authKey":"0011****eeff"}"""),
        )
        assertTrue("Expected MaskedDetected but got $multiMasked", multiMasked is AuthKeyFilterResult.MaskedDetected)

        val bannerOnly = XiaomiAuthKeyFilter.extractCandidates(
            listOf("*** Mi Fitness Sync Log Start ***", "device=Band9 status=ok"),
        )
        assertEquals(AuthKeyFilterResult.NoValidCandidates, bannerOnly)

        assertTrue(XiaomiAuthKeyFilter.isVersionAtLeast("v2.0.0", "1.0.0"))
        assertFalse(XiaomiAuthKeyFilter.isVersionAtLeast("v0.9.9", "1.0.0"))

        val crypto = EdgeBleCrypto().apply { matchingKeyHex = "aabbccddeeff00112233445566778899" }
        val adapter = BleV2FallbackAdapter(EdgeBleGatt(), crypto)
        val mixedStaleAndMasked = adapter.connectAndAuthenticate(
            rawAuthKeyCandidates = listOf(
                "authKey=11112222333344445555666677778888",
                "authKey=aabb****8899",
            ),
            phoneNonce16 = ByteArray(16) { 1 },
        )
        assertEquals(XiaomiErrorCode.BLE_AUTH_KEY_MASKED, (mixedStaleAndMasked as XiaomiResult.Failure).code)

        val excessiveCap = XiaomiAuthKeyFilter.validateLeastPrivilegeCapability(0x0000_0105u)
        assertEquals(XiaomiErrorCode.INVALID_BLE_INPUT, (excessiveCap as XiaomiResult.Failure).code)
    }

    @Test
    fun autoYieldHandlesIdleWithoutTripNoPrematureYieldRepeatedMarkIdleAndOutOfOrderCheck() {
        val crypto = EdgeBleCrypto().apply { alwaysReturnYieldTrue = true }
        val gatt = EdgeBleGatt()
        val adapter = BleV2FallbackAdapter(gatt, crypto)
        val key = listOf("00112233445566778899aabbccddeeff")
        val nonce = ByteArray(16) { 1 }

        // Case 1: markTripIdle at 40_000 must NOT prematurely yield at 40_001 even if stale core flag is true
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        adapter.setSessionActive(true)
        adapter.markTripIdle(nowMs = 40_000L)
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 40_001L))
        assertTrue(adapter.isConnected())

        // Repeated markTripIdle while already IDLE must NOT reset the 30s countdown
        adapter.markTripIdle(nowMs = 65_000L)
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 69_999L))
        assertTrue(adapter.checkAutoYieldIdle(nowMs = 70_000L))
        assertFalse(adapter.isConnected())

        // Case 2: Connected while IDLE (never started a trip) still auto-yields after 30s
        crypto.alwaysReturnYieldTrue = false
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 100_000L))
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 129_999L))
        assertTrue(adapter.checkAutoYieldIdle(nowMs = 130_000L))
        assertFalse(adapter.isConnected())

        // Case 3: An out-of-order check cannot move the current idle deadline earlier.
        assertTrue(adapter.connectAndAuthenticate(key, nonce) is XiaomiResult.Success)
        adapter.markTripIdle(nowMs = 200_000L)
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 50_000L))
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 79_999L))
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 80_000L))
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 200_001L))
        assertTrue(adapter.isConnected())
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 229_999L))
        assertTrue(adapter.checkAutoYieldIdle(nowMs = 230_000L))
        assertFalse(adapter.checkAutoYieldIdle(nowMs = 230_000L))
    }

    @Test
    fun recoversStrandedQueueSurfacesSyncAckFailureHandlesClockRollbackAndClearsErrorsOnYield() = runTest {
        val client = EdgeXmsClient()
        var pendingAck: ((UByte, Boolean, XiaomiErrorCode?) -> Unit)? = null
        var failSeq2 = true
        client.sendHandler = { frame, onAck ->
            when (frame.seq.toInt()) {
                1 -> { pendingAck = onAck; XiaomiResult.Success(Unit) }
                2 -> if (failSeq2) XiaomiResult.Failure(XiaomiErrorCode.BLE_LINK_LOST, "blip") else XiaomiResult.Success(Unit)
                else -> { onAck(frame.seq, true, null); XiaomiResult.Success(Unit) }
            }
        }
        val adapter = XmsWearableAdapter(client)
        assertTrue(adapter.runPreFlightCheck("vn.navi.vela", "0.0.0") is XiaomiResult.Success)

        // Non-timeout prepare failure does not retry
        client.prepareResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION)
        val delays = mutableListOf<Long>()
        val noRetryAdapter = XmsWearableAdapter(client, sleeper = { delays += it })
        val prepFail = noRetryAdapter.installOfflineRpk(OfflineRpkPackage("vn.navi.vela", "1.0.0", byteArrayOf(1, 2)))
        assertEquals(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, (prepFail as XiaomiResult.Failure).code)
        assertEquals(1, client.prepareCalls)
        assertTrue(delays.isEmpty())

        // Stranded queue recovery: seq 1 in-flight, seq 2 & 3 queued; seq 2 fails dispatch -> tick must drain seq 3
        adapter.setSessionActive(true)
        adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1)), nowMs = 1_000L)
        adapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(2)), nowMs = 1_050L)
        adapter.sendFrame(XiaomiTxFrame(3u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(3)), nowMs = 1_060L)
        pendingAck?.invoke(1u, true, null)
        assertEquals(listOf(1.toUByte(), 2.toUByte()), client.sentFrames.map { it.seq })
        adapter.tick(nowMs = 1_200L)
        assertEquals(listOf(1.toUByte(), 2.toUByte(), 3.toUByte()), client.sentFrames.map { it.seq })

        // Sync negative ACK must surface Failure from sendFrame
        client.sendHandler = { frame, onAck ->
            onAck(frame.seq, false, XiaomiErrorCode.BLE_LINK_LOST)
            XiaomiResult.Success(Unit)
        }
        val syncFail = adapter.sendFrame(XiaomiTxFrame(4u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(4)), nowMs = 2_000L)
        assertTrue("Expected Failure on sync NACK, got $syncFail", syncFail is XiaomiResult.Failure)
        assertEquals(XiaomiErrorCode.BLE_LINK_LOST, (syncFail as XiaomiResult.Failure).code)

        // Yield clears stale lastError
        adapter.yieldToCompanion()
        assertNull(adapter.lastErrorCode())

        // Clock rollback does not stall Force-Unlock 800ms
        client.sendHandler = { _, _ -> XiaomiResult.Success(Unit) }
        adapter.setSessionActive(true)
        adapter.sendFrame(XiaomiTxFrame(5u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(5)), nowMs = 50_000L)
        assertFalse(adapter.tick(nowMs = 10_000L))
        assertFalse(adapter.tick(nowMs = 10_799L))
        assertTrue(adapter.tick(nowMs = 10_800L))

        // BleV2 uninstall preserves BLE_SESSION_HELD_BY_COMPANION
        val gatt = EdgeBleGatt().apply {
            uninstallResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "held")
        }
        val bleAdapter = BleV2FallbackAdapter(gatt, EdgeBleCrypto())
        assertTrue(bleAdapter.connectAndAuthenticate(listOf("00112233445566778899aabbccddeeff"), ByteArray(16) { 1 }) is XiaomiResult.Success)
        val unRes = bleAdapter.uninstallOfflineRpk("vn.navi.vela")
        assertEquals(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, (unRes as XiaomiResult.Failure).code)
        bleAdapter.yieldToCompanionNow()
        assertNull(bleAdapter.lastErrorCode())
    }
}
