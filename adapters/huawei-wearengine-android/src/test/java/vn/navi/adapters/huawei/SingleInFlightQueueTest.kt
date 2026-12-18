package vn.navi.adapters.huawei

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SingleInFlightQueueTest {

    @Test
    fun enforcesStrictSingleInFlightAndPriorityOrderingWithLatestOnlyP1() {
        val queue = SingleInFlightQueue()

        assertTrue(queue.enqueue(HuaweiTxFrame(1u, HuaweiTxPriority.P2_PREEMPTIBLE_MAP, byteArrayOf(3))) is HuaweiResult.Success)
        assertTrue(queue.enqueue(HuaweiTxFrame(2u, HuaweiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(2, 1))) is HuaweiResult.Success)
        assertTrue(queue.enqueue(HuaweiTxFrame(3u, HuaweiTxPriority.P1_LATEST_TELEMETRY, byteArrayOf(2, 2))) is HuaweiResult.Success)
        assertTrue(queue.enqueue(HuaweiTxFrame(4u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(6))) is HuaweiResult.Success)

        val d1 = queue.pollNextForDispatch(nowMs = 1_000L)
        assertNotNull(d1)
        assertEquals(4.toUByte(), d1!!.frame.seq)
        assertTrue(queue.isTransferring)

        // Strict 1-in-flight: cannot dispatch another frame while transferring
        assertNull(queue.pollNextForDispatch(nowMs = 1_200L))

        assertTrue(queue.completeTransfer(d1.token, success = true))
        assertFalse(queue.isTransferring)

        // Latest P1 (seq 3) overwrote older P1 (seq 2) and preempts P2 (seq 1)
        val d2 = queue.pollNextForDispatch(nowMs = 1_300L)
        assertEquals(3.toUByte(), d2!!.frame.seq)
        assertTrue(queue.completeTransfer(d2.token, success = true))

        val d3 = queue.pollNextForDispatch(nowMs = 1_400L)
        assertEquals(1.toUByte(), d3!!.frame.seq)
        assertTrue(queue.completeTransfer(d3.token, success = true))
        assertNull(queue.pollNextForDispatch(nowMs = 1_500L))
    }

    @Test
    fun enforcesForceUnlock1500msIgnoresStaleCompletionAndFlagsUpdatingStuck() {
        val queue = SingleInFlightQueue()
        queue.enqueue(HuaweiTxFrame(10u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(1)))
        queue.enqueue(HuaweiTxFrame(11u, HuaweiTxPriority.P2_PREEMPTIBLE_MAP, byteArrayOf(3)))

        val first = queue.pollNextForDispatch(nowMs = 5_000L)!!
        assertFalse(queue.checkForceUnlock(nowMs = 6_499L).unlocked)
        assertTrue(queue.isTransferring)

        val unlock1 = queue.checkForceUnlock(nowMs = 6_500L)
        assertTrue(unlock1.unlocked)
        assertFalse(unlock1.updatingStuckDetected)
        assertFalse(queue.isTransferring)
        // P2 map frame was dropped to shed congestion on force-unlock
        assertNull(queue.pollNextForDispatch(nowMs = 6_510L))

        // Stale completion for first.token must be ignored
        queue.enqueue(HuaweiTxFrame(12u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(2)))
        val second = queue.pollNextForDispatch(nowMs = 7_000L)!!
        assertFalse(queue.completeTransfer(first.token, success = true))
        assertTrue(queue.isTransferring)

        // 2nd and 3rd consecutive force-unlocks trigger HUAWEI_UPDATING_STUCK detection
        val unlock2 = queue.checkForceUnlock(nowMs = 8_500L)
        assertTrue(unlock2.unlocked)
        assertFalse(unlock2.updatingStuckDetected)

        queue.enqueue(HuaweiTxFrame(13u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(3)))
        queue.pollNextForDispatch(nowMs = 9_000L)!!
        val unlock3 = queue.checkForceUnlock(nowMs = 10_500L)
        assertTrue(unlock3.unlocked)
        assertTrue(unlock3.updatingStuckDetected)
        assertTrue(queue.isUpdatingStuckSuspected)

        queue.clearSession()
        assertFalse(queue.isUpdatingStuckSuspected)
        assertFalse(queue.isTransferring)
    }

    @Test
    fun returnsQueueFullWhenBoundedP0QueueReachesCapacity() {
        val queue = SingleInFlightQueue()
        repeat(SingleInFlightQueue.MAX_P0_QUEUE_SIZE) { i ->
            val ok = queue.enqueue(HuaweiTxFrame((i + 1).toUByte(), HuaweiTxPriority.P0_CRITICAL, byteArrayOf(i.toByte())))
            assertTrue(ok is HuaweiResult.Success)
        }
        val overflow = queue.enqueue(HuaweiTxFrame(99u, HuaweiTxPriority.P0_CRITICAL, byteArrayOf(9)))
        assertEquals(HuaweiErrorCode.BLE_QUEUE_FULL, (overflow as HuaweiResult.Failure).code)
    }
}
