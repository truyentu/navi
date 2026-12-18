package vn.navi.adapters.xiaomi

import java.security.MessageDigest
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class XmsWearableAdapterTest {

    private class FakeXmsTransport : XmsTransportClient {
        var packages: Set<String> = setOf("com.xiaomi.wearable")
        var preFlightResult: XiaomiResult<WatchPreFlightInfo> = XiaomiResult.Success(
            WatchPreFlightInfo("Band 9", freeStorageMb = 12, batteryPct = 65, installedApps = mapOf("vn.navi.vela" to "1.0.0")),
        )
        var prepareFailuresRemaining: Int = 0
        var prepareFailureCode: XiaomiErrorCode = XiaomiErrorCode.BLE_INSTALL_PREPARE_TIMEOUT
        var pushResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var uninstallResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var sendResult: XiaomiResult<Unit> = XiaomiResult.Success(Unit)
        var autoAck: Boolean = false
        var prepareCalls: Int = 0
        var pushedBytes: ByteArray? = null
        var pingCalls: Int = 0
        var releaseCalls: Int = 0
        val sentFrames = mutableListOf<XiaomiTxFrame>()
        val pendingAcks = mutableListOf<Pair<UByte, (UByte, Boolean, XiaomiErrorCode?) -> Unit>>()

        override fun installedCompanionPackages(): Set<String> = packages
        override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> = preFlightResult

        override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> {
            prepareCalls++
            if (prepareFailuresRemaining > 0) {
                prepareFailuresRemaining--
                return XiaomiResult.Failure(prepareFailureCode, "retry-$prepareCalls")
            }
            return XiaomiResult.Success(Unit)
        }

        override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> {
            pushedBytes = rpkBytes.copyOf()
            return pushResult
        }

        override fun uninstallApp(appId: String): XiaomiResult<Unit> = uninstallResult

        override fun sendMessage(
            frame: XiaomiTxFrame,
            onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
        ): XiaomiResult<Unit> {
            if (sendResult is XiaomiResult.Failure) return sendResult
            sentFrames += frame
            if (autoAck) onAck(frame.seq, true, null) else pendingAcks += frame.seq to onAck
            return XiaomiResult.Success(Unit)
        }

        override fun ping(): XiaomiResult<WatchPreFlightInfo> {
            pingCalls++
            return preFlightResult
        }

        override fun releaseSession() {
            releaseCalls++
        }
    }

    private fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

    @Test
    fun preFlightRejectsLowStorageLowBatteryAndOutdatedApp() {
        val transport = FakeXmsTransport()
        val adapter = XmsWearableAdapter(transport)

        assertTrue(adapter.hasSupportedCompanion())
        transport.preFlightResult = XiaomiResult.Success(WatchPreFlightInfo("Band 9", freeStorageMb = 4, batteryPct = 80, installedApps = emptyMap()))
        val lowStorage = adapter.runPreFlightCheck("vn.navi.vela", "1.0.0")
        assertEquals(XiaomiErrorCode.WATCH_STORAGE_LOW, (lowStorage as XiaomiResult.Failure).code)

        transport.preFlightResult = XiaomiResult.Success(WatchPreFlightInfo("Band 9", freeStorageMb = 10, batteryPct = 14, installedApps = emptyMap()))
        val lowBat = adapter.runPreFlightCheck("vn.navi.vela", "1.0.0")
        assertEquals(XiaomiErrorCode.WATCH_BATTERY_LOW, (lowBat as XiaomiResult.Failure).code)

        transport.preFlightResult = XiaomiResult.Success(
            WatchPreFlightInfo("Band 9", freeStorageMb = 10, batteryPct = 50, installedApps = mapOf("vn.navi.vela" to "0.9.5")),
        )
        val outdated = adapter.runPreFlightCheck("vn.navi.vela", "1.0.0", requireInstalled = true)
        assertEquals(XiaomiErrorCode.WATCH_APP_OUTDATED, (outdated as XiaomiResult.Failure).code)
    }

    @Test
    fun prepareInstallAppRetriesWith1s2s4sBackoffAndSucceedsOffline() = runTest {
        val transport = FakeXmsTransport().apply { prepareFailuresRemaining = 3 }
        val delays = mutableListOf<Long>()
        val adapter = XmsWearableAdapter(transport, sleeper = { delays += it })
        val rpkBytes = byteArrayOf(0x50, 0x4B, 0x03, 0x04, 0x11, 0x22)
        val pkg = OfflineRpkPackage("vn.navi.vela", "1.0.0", rpkBytes, expectedSha256Hex = sha256Hex(rpkBytes))

        val res = adapter.installOfflineRpk(pkg)
        assertTrue(res is XiaomiResult.Success)
        assertEquals(4, transport.prepareCalls)
        assertEquals(listOf(1_000L, 2_000L, 4_000L), delays)
        assertTrue(rpkBytes.contentEquals(transport.pushedBytes))
    }

    @Test
    fun prepareInstallTimeoutExhaustsAllBackoffRetriesAndReturnsTimeoutCode() = runTest {
        val transport = FakeXmsTransport().apply { prepareFailuresRemaining = 10 }
        val delays = mutableListOf<Long>()
        val adapter = XmsWearableAdapter(transport, sleeper = { delays += it })
        val pkg = OfflineRpkPackage("vn.navi.vela", "1.0.0", byteArrayOf(1, 2, 3))

        val res = adapter.installOfflineRpk(pkg)
        assertEquals(XiaomiErrorCode.BLE_INSTALL_PREPARE_TIMEOUT, (res as XiaomiResult.Failure).code)
        assertEquals(listOf(1_000L, 2_000L, 4_000L), delays)
        assertNull(transport.pushedBytes)
    }

    @Test
    fun offlineInstallRejectsShaMismatchAndUninstallFailureMapsCleanly() = runTest {
        val transport = FakeXmsTransport()
        val adapter = XmsWearableAdapter(transport)
        val badPkg = OfflineRpkPackage("vn.navi.vela", "1.0.0", byteArrayOf(1, 2, 3), expectedSha256Hex = "0".repeat(64))

        val badInstall = adapter.installOfflineRpk(badPkg)
        assertEquals(XiaomiErrorCode.INVALID_BLE_INPUT, (badInstall as XiaomiResult.Failure).code)
        assertEquals(0, transport.prepareCalls)

        transport.uninstallResult = XiaomiResult.Failure(XiaomiErrorCode.WATCH_UNINSTALL_FAILED, "watch-nack")
        val badUninstall = adapter.uninstallOfflineRpk("vn.navi.vela")
        assertEquals(XiaomiErrorCode.WATCH_UNINSTALL_FAILED, (badUninstall as XiaomiResult.Failure).code)
    }

    @Test
    fun enforcesForceUnlock800msStaleAckProtectionAndQueueFull() {
        val transport = FakeXmsTransport()
        val adapter = XmsWearableAdapter(transport)
        adapter.setSessionActive(true)

        val f1 = XiaomiTxFrame(1u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(1))
        val first = adapter.sendFrame(f1, nowMs = 1_000L) as XiaomiResult.Success
        assertTrue(first.value.dispatched)
        assertTrue(adapter.isTransferring())

        repeat(XmsWearableAdapter.MAX_P0_QUEUE_SIZE) { i ->
            val queued = adapter.sendFrame(XiaomiTxFrame((i + 2).toUByte(), XiaomiTxPriority.P0_CRITICAL, byteArrayOf(i.toByte())), nowMs = 1_100L)
            assertTrue(queued is XiaomiResult.Success && queued.value.queued)
        }
        val overflow = adapter.sendFrame(XiaomiTxFrame(99u, XiaomiTxPriority.P0_CRITICAL, byteArrayOf(9)), nowMs = 1_150L)
        assertEquals(XiaomiErrorCode.BLE_QUEUE_FULL, (overflow as XiaomiResult.Failure).code)

        assertFalse(adapter.tick(nowMs = 1_799L))
        assertTrue(adapter.tick(nowMs = 1_800L))
        assertEquals(1, adapter.forceUnlockCount())
        assertEquals(2, transport.sentFrames.size)
        assertEquals(2.toUByte(), transport.sentFrames[1].seq)

        // Late ACK for already force-unlocked seq 1 must NOT unlock in-flight seq 2
        adapter.onAckReceived(seq = 1u, success = true, nowMs = 1_850L)
        assertTrue(adapter.isTransferring())
        assertEquals(2, transport.sentFrames.size)

        adapter.onAckReceived(seq = 2u, success = true, nowMs = 1_900L)
        assertEquals(3, transport.sentFrames.size)
    }

    @Test
    fun enforcesZeroSpamIdleSilenceAndForegroundOnlyPing() {
        val transport = FakeXmsTransport()
        val adapter = XmsWearableAdapter(transport)
        adapter.setSessionActive(false)

        val idleTx = adapter.sendFrame(XiaomiTxFrame(1u, XiaomiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(0x02)), nowMs = 5_000L)
        assertTrue(idleTx is XiaomiResult.Success && idleTx.value.droppedDueToIdle)
        assertEquals(0, transport.sentFrames.size)

        val bgPing = adapter.pingForeground(isDashboardInForeground = false)
        assertTrue(bgPing is XiaomiResult.Success && bgPing.value == null)
        assertEquals(0, transport.pingCalls)

        val fgPing = adapter.pingForeground(isDashboardInForeground = true)
        assertTrue(fgPing is XiaomiResult.Success && fgPing.value != null)
        assertEquals(1, transport.pingCalls)

        adapter.yieldToCompanion()
        assertEquals(1, transport.releaseCalls)
    }
}
