package vn.navi.adapters.xiaomi

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class XiaomiAdapterSoakTest {

    @Test
    fun soakCycleContinuous3600TicksAnd8HourIdleSilenceProducesZeroStuckLocksAndZeroIdlePackets() {
        var writtenCount = 0
        var ackCallback: ((UByte, Boolean, XiaomiErrorCode?) -> Unit)? = null
        var lastSeq: UByte = 0u
        var disconnects = 0

        val crypto = object : BleV2CryptoBridge {
            private var idleStart: ULong? = null
            override fun startAuth(phoneNonce16: ByteArray): ByteArray = byteArrayOf(1) + phoneNonce16
            override fun verifyStep2Candidates(
                phoneNonce16: ByteArray,
                watchNonce16: ByteArray,
                watchHmac32: ByteArray,
                candidateKeys: List<ByteArray>,
            ): BleV2Step2Match = BleV2Step2Match(true, 0)

            override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray = byteArrayOf(3)
            override fun encryptFrame(plaintext: ByteArray): ByteArray = plaintext
            override fun decryptFrame(ciphertext: ByteArray): ByteArray = ciphertext
            override fun shouldYieldIdle(nowMs: ULong): Boolean {
                val s = idleStart ?: run { idleStart = nowMs; return false }
                return nowMs >= s && (nowMs - s) >= 30_000uL
            }
        }

        val gatt = object : BleV2GattClient {
            override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
                XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16), ByteArray(32)))

            override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun writeEncryptedFrame(
                seq: UByte,
                ciphertext: ByteArray,
                onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
            ): XiaomiResult<Unit> {
                writtenCount++
                lastSeq = seq
                ackCallback = onAck
                return XiaomiResult.Success(Unit)
            }

            override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
                XiaomiResult.Success(WatchPreFlightInfo("Band 9", 15, 80, emptyMap()))

            override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)
            override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()
            override fun disconnectAndYield() {
                disconnects++
            }
        }

        val adapter = BleV2FallbackAdapter(gatt, crypto)
        assertTrue(
            adapter.connectAndAuthenticate(
                listOf("00112233445566778899aabbccddeeff"),
                ByteArray(16) { 0x44 },
            ) is XiaomiResult.Success,
        )
        adapter.setSessionActive(true)

        var nowMs = 1_000L
        var injectedDrops = 0
        var inboundRxCount = 0
        for (tick in 1..3_600) {
            nowMs += 1_000L
            val seq = (tick and 0xFF).toUByte()
            val res = adapter.sendFrame(XiaomiTxFrame(seq, XiaomiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02, seq.toByte())), nowMs)
            assertTrue("tick $tick failed: $res", res is XiaomiResult.Success)
            if (tick % 45 == 0) {
                // Simulate lost GATT callback -> must recover via 800ms Force-Unlock
                injectedDrops++
                adapter.tick(nowMs + BleV2FallbackAdapter.FORCE_UNLOCK_MS)
            } else {
                ackCallback?.invoke(lastSeq, true, null)
            }
            if (tick % 60 == 0) {
                val p0 = adapter.sendFrame(XiaomiTxFrame(((tick + 128) and 0xFF).toUByte(), XiaomiTxPriority.P0_CRITICAL, byteArrayOf(0x06)), nowMs + 100L)
                assertTrue(p0 is XiaomiResult.Success)
                ackCallback?.invoke(lastSeq, true, null)
            }
            if (tick % 30 == 0) {
                val rxWire = byteArrayOf(0xA1.toByte(), 0x05, seq.toByte(), 0x00, 1, 0, 7, 0, 0, 0, 0, 75, 50, 0x00)
                val rx = adapter.onEncryptedBytesReceived(rxWire)
                assertTrue("tick $tick inbound RX failed: $rx", rx is XiaomiResult.Success && rx.value.contentEquals(rxWire))
                inboundRxCount++
            }
        }
        assertEquals(injectedDrops, adapter.forceUnlockCount())
        assertEquals(120, inboundRxCount)
        assertTrue(writtenCount >= 3_600)

        // End trip -> Auto-Yield after 30s + 8 hours (28,800 ticks) of strict IDLE silence
        val writtenAtTripEnd = writtenCount
        adapter.markTripIdle(nowMs)
        var yielded = false
        for (idleSec in 1..28_800) {
            nowMs += 1_000L
            if (adapter.checkAutoYieldIdle(nowMs)) yielded = true
            val attempt = adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02)), nowMs)
            assertTrue(attempt is XiaomiResult.Success && attempt.value.droppedDueToIdle)
        }
        assertTrue(yielded)
        assertFalse(adapter.isConnected())
        assertEquals(1, disconnects)
        assertEquals(writtenAtTripEnd, writtenCount)
    }
}
