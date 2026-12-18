package vn.navi.adapters.xiaomi

import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class BleV2FallbackAdapterTest {

    private class FakeBleCrypto : BleV2CryptoBridge {
        var matchingKeyHex: String? = "00112233445566778899aabbccddeeff"
        var lastBuiltCapability: UInt? = null
        var idleYieldStartMs: ULong? = null

        override fun startAuth(phoneNonce16: ByteArray): ByteArray = byteArrayOf(0x01, 0x00) + phoneNonce16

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

        override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray {
            if (leastPrivilegeCapability == 0u || leastPrivilegeCapability == UInt.MAX_VALUE) {
                throw IllegalArgumentException("forbidden capability")
            }
            lastBuiltCapability = leastPrivilegeCapability
            return byteArrayOf(0x03, (leastPrivilegeCapability and 0xFFu).toByte()) + phoneName.toByteArray()
        }

        override fun encryptFrame(plaintext: ByteArray): ByteArray = plaintext.map { (it.toInt() xor 0x5A).toByte() }.toByteArray()
        override fun decryptFrame(ciphertext: ByteArray): ByteArray = ciphertext.map { (it.toInt() xor 0x5A).toByte() }.toByteArray()

        override fun shouldYieldIdle(nowMs: ULong): Boolean {
            val start = idleYieldStartMs ?: run {
                idleYieldStartMs = nowMs
                return false
            }
            return nowMs >= start && (nowMs - start) >= 30_000uL
        }
    }

    private class FakeBleGatt : BleV2GattClient {
        var connectResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var step2Result: XiaomiResult<BleV2Step2Challenge> = XiaomiResult.Success(
            BleV2Step2Challenge(ByteArray(16) { 0x22 }, ByteArray(32) { 0x33 }),
        )
        var step3Result: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var preFlightResult: XiaomiResult<WatchPreFlightInfo> = XiaomiResult.Success(
            WatchPreFlightInfo("Band 9 Pro", freeStorageMb = 14, batteryPct = 72, installedApps = emptyMap()),
        )
        var prepareFailuresRemaining: Int = 0
        var autoAck: Boolean = false
        var disconnectCalls: Int = 0
        var prepareCalls: Int = 0
        var pingCalls: Int = 0
        val writtenFrames = mutableListOf<Pair<UByte, ByteArray>>()

        override fun connect(): XiaomiResult<Unit> = connectResult
        override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> = step2Result
        override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = step3Result

        override fun writeEncryptedFrame(
            seq: UByte,
            ciphertext: ByteArray,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> {
            writtenFrames += seq to ciphertext
            if (autoAck) onAck(seq, true, null)
            return XiaomiResult.Success(Unit)
        }

        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> = preFlightResult
        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> {
            prepareCalls++
            return if (prepareFailuresRemaining-- > 0) {
                XiaomiResult.Failure(XiaomiErrorCode.BLE_INSTALL_PREPARE_TIMEOUT)
            } else {
                XiaomiResult.Success(Unit)
            }
        }

        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        override fun ping(): XiaomiResult<WatchPreFlightInfo> {
            pingCalls++
            return preFlightResult
        }

        override fun disconnectAndYield() {
            disconnectCalls++
        }
    }

    @Test
    fun detectsMaskedAuthKeyLogAndRejectsWrongKeyOrCompanionConflict() {
        val crypto = FakeBleCrypto()
        val gatt = FakeBleGatt()
        val adapter = BleV2FallbackAdapter(gatt, crypto)
        val nonce = ByteArray(16) { 0x11 }

        val masked = adapter.connectAndAuthenticate(
            rawAuthKeyCandidates = listOf("authKey=00112233****8899aabb****ddeeff"),
            phoneNonce16 = nonce,
        )
        assertEquals(XiaomiErrorCode.BLE_AUTH_KEY_MASKED, (masked as XiaomiResult.Failure).code)
        assertFalse(adapter.isConnected())

        val jsonMasked = adapter.connectAndAuthenticate(
            rawAuthKeyCandidates = listOf("""{"device":"Band 9","authKey":"a1b2****ef01"}"""),
            phoneNonce16 = nonce,
        )
        assertEquals(XiaomiErrorCode.BLE_AUTH_KEY_MASKED, (jsonMasked as XiaomiResult.Failure).code)

        val rejected = adapter.connectAndAuthenticate(
            rawAuthKeyCandidates = listOf("ffeeddccbbaa99887766554433221100"),
            phoneNonce16 = nonce,
        )
        assertEquals(XiaomiErrorCode.BLE_AUTH_KEY_REJECTED, (rejected as XiaomiResult.Failure).code)
        assertEquals(1, gatt.disconnectCalls)

        gatt.connectResult = XiaomiResult.Failure(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, "mi-fitness-active")
        val held = adapter.connectAndAuthenticate(
            rawAuthKeyCandidates = listOf("00112233445566778899aabbccddeeff"),
            phoneNonce16 = nonce,
        )
        assertEquals(XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION, (held as XiaomiResult.Failure).code)
    }

    @Test
    fun rejectsAllOnesAndZeroCapabilityMaskForLeastPrivilegeSafety() {
        val crypto = FakeBleCrypto()
        val gatt = FakeBleGatt()
        val adapter = BleV2FallbackAdapter(gatt, crypto)
        val nonce = ByteArray(16) { 0x11 }
        val validKey = listOf("authKey=00112233445566778899aabbccddeeff")

        val allOnes = adapter.connectAndAuthenticate(validKey, nonce, capabilityMask = UInt.MAX_VALUE)
        assertEquals(XiaomiErrorCode.INVALID_BLE_INPUT, (allOnes as XiaomiResult.Failure).code)

        val zeroMask = adapter.connectAndAuthenticate(validKey, nonce, capabilityMask = 0u)
        assertEquals(XiaomiErrorCode.INVALID_BLE_INPUT, (zeroMask as XiaomiResult.Failure).code)
        assertEquals(null, crypto.lastBuiltCapability)

        val ok = adapter.connectAndAuthenticate(validKey, nonce)
        assertTrue(ok is XiaomiResult.Success && ok.value == 0)
        assertEquals(XiaomiAuthKeyFilter.DEFAULT_LEAST_PRIVILEGE_CAPABILITY, crypto.lastBuiltCapability)
    }

    @Test
    fun enforcesAutoYield30sForceUnlock800msEncryptedRoundTripAndOfflineInstall() = runTest {
        val crypto = FakeBleCrypto()
        val gatt = FakeBleGatt()
        val delays = mutableListOf<Long>()
        val adapter = BleV2FallbackAdapter(gatt, crypto, sleeper = { delays += it })
        val nonce = ByteArray(16) { 0x11 }

        val auth = adapter.connectAndAuthenticate(
            listOf("noise line", "token: 11112222333344445555666677778888", "authKey=00112233445566778899aabbccddeeff"),
            nonce,
        )
        assertEquals(1, (auth as XiaomiResult.Success).value)

        // Offline RPK install with 1s->2s->4s retry
        gatt.prepareFailuresRemaining = 2
        val installed = adapter.installOfflineRpk(OfflineRpkPackage("vn.navi.vela", "1.0.0", byteArrayOf(9, 8, 7)))
        assertTrue(installed is XiaomiResult.Success)
        assertEquals(listOf(1_000L, 2_000L), delays)

        // Active encrypted TX + Force-Unlock 800ms
        adapter.setSessionActive(true)
        val plain = byteArrayOf(0xA1.toByte(), 0x02, 0x01, 0x00, 0x12)
        assertTrue(adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, plain), nowMs = 10_000L) is XiaomiResult.Success)
        val decoded = adapter.onEncryptedBytesReceived(gatt.writtenFrames.first().second) as XiaomiResult.Success
        assertTrue(plain.contentEquals(decoded.value))

        adapter.sendFrame(XiaomiTxFrame(2u, XiaomiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02)), nowMs = 10_100L)
        assertFalse(adapter.tick(nowMs = 10_799L))
        assertTrue(adapter.tick(nowMs = 10_800L))
        assertEquals(2, gatt.writtenFrames.size)

        // End trip -> IDLE silence + Auto-Yield BLE at 30_000ms
        adapter.markTripIdle(nowMs = 20_000L)
        val idleDrop = adapter.sendFrame(XiaomiTxFrame(3u, XiaomiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02)), nowMs = 25_000L)
        assertTrue(idleDrop is XiaomiResult.Success && idleDrop.value.droppedDueToIdle)
        assertEquals(2, gatt.writtenFrames.size)

        assertFalse(adapter.checkAutoYieldIdle(nowMs = 49_999L))
        assertTrue(adapter.isConnected())
        assertTrue(adapter.checkAutoYieldIdle(nowMs = 50_000L))
        assertFalse(adapter.isConnected())
        assertEquals(1, gatt.disconnectCalls)
    }
}
