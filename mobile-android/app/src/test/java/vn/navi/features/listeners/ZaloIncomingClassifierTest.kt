package vn.navi.features.listeners

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.TxPriority
import vn.navi.core.mock.decodeUwpFrame

class ZaloIncomingClassifierTest {

    private lateinit var classifier: ZaloIncomingClassifier
    private lateinit var core: StubNaviCoreGateway

    @Before
    fun setUp() {
        classifier = ZaloIncomingClassifier()
        core = StubNaviCoreGateway.createDefault()
    }

    @Test
    fun enqueues0x06WithoutConsumingTxQueueAndDispatchesUnder200Ms() {
        val notif = NotificationSnapshot(
            key = "0|com.zing.zalo|101|null|1000",
            packageName = "com.zing.zalo",
            title = "Minh Video",
            text = "Cuộc gọi thoại đến",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Nghe", "Từ chối"),
            postedAtMs = 10_000L,
        )

        val t0 = System.nanoTime()
        val bridge = ZaloCallAlertBridge(classifier = classifier, core = core)
        val alert = bridge.onNotificationPosted(notif, nowMs = 10_005L)
        val elapsedMs = (System.nanoTime() - t0) / 1_000_000L

        assertNotNull(alert)
        assertTrue("CallAlert enqueue must be < 200ms, took ${elapsedMs}ms", elapsedMs < 200L)
        assertEquals(1.toUByte(), alert!!.appId)
        assertEquals("Minh Video", alert.callerName)
        assertTrue(alert.isRinging)
        assertFalse("Caller name containing 'Video' must not set isVideoCall", alert.isVideoCall)

        // Transport adapter polls TX queue afterwards; bridge must NOT have dropped the packet.
        val pkt = core.pollNextTxFrame(10_010uL)
        assertNotNull("0x06 CallAlert must remain in core TX queue for transport", pkt)
        assertEquals(TxPriority.P0_CRITICAL, pkt!!.priority)
        assertEquals(6.toUByte(), decodeUwpFrame(pkt.wireBytes).msgType)
    }

    @Test
    fun rejectsOutgoingNbspChronometerSingleButtonAndFriendRequestNotifications() {
        val outgoingNbsp = NotificationSnapshot(
            key = "0|com.zing.zalo|102|null|1000",
            packageName = "com.zing.zalo",
            title = "Trần Hoàng Nam",
            text = "Đang\u00A0gọi...",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Nghe", "Từ chối"),
            postedAtMs = 11_000L,
        )
        assertTrue(classifier.classify(outgoingNbsp) is ZaloCallDecision.Ignored)

        val activeTimer = outgoingNbsp.copy(text = "Cuộc gọi thoại Zalo", usesChronometer = true)
        assertTrue(classifier.classify(activeTimer) is ZaloCallDecision.Ignored)

        val singleButton = outgoingNbsp.copy(text = "Cuộc gọi đến", actionTitles = listOf("Kết thúc"))
        assertTrue(classifier.classify(singleButton) is ZaloCallDecision.Ignored)

        val friendRequest = NotificationSnapshot(
            key = "0|com.zing.zalo|109|null|1000",
            packageName = "com.zing.zalo",
            title = "Nguyễn Văn B",
            text = "Đã gửi lời mời kết bạn",
            subText = null,
            category = "social",
            flags = 0,
            usesChronometer = false,
            actionTitles = listOf("Chấp nhận", "Từ chối"),
            postedAtMs = 11_500L,
        )
        assertTrue("Friend request must NOT trigger 0x06 CallAlert", classifier.classify(friendRequest) is ZaloCallDecision.Ignored)
    }

    @Test
    fun emitsCallEndedBothOnAnsweredTransitionAndOnNotificationRemoved() {
        val bridge = ZaloCallAlertBridge(classifier = classifier, core = core)
        val incomingVideo = NotificationSnapshot(
            key = "0|com.zing.zalo|105|null|1000",
            packageName = "com.zing.zalo",
            title = "Lê Thị Hương",
            text = "Cuộc gọi video đến",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Trả lời", "Từ chối"),
            postedAtMs = 12_000L,
        )
        assertNotNull(bridge.onNotificationPosted(incomingVideo, nowMs = 12_001L))
        val ringFrame = decodeUwpFrame(core.pollNextTxFrame(12_002uL)!!.wireBytes)
        assertEquals(5.toUByte(), ringFrame.flags)

        val answeredUpdate = incomingVideo.copy(text = "Đang gọi", usesChronometer = true, actionTitles = listOf("Kết thúc"))
        val endedByAnswer = bridge.onNotificationPosted(answeredUpdate, nowMs = 15_000L)
        assertNotNull(endedByAnswer)
        assertTrue(endedByAnswer!!.isEnded)
        assertEquals(2.toUByte(), decodeUwpFrame(core.pollNextTxFrame(15_001uL)!!.wireBytes).flags and 2.toUByte())

        val secondCall = incomingVideo.copy(key = "0|com.zing.zalo|106|null|1000")
        assertNotNull(bridge.onNotificationPosted(secondCall, nowMs = 20_000L))
        core.pollNextTxFrame(20_001uL)

        val endedByRemove = bridge.onNotificationRemoved(secondCall.key, nowMs = 22_000L)
        assertNotNull(endedByRemove)
        assertTrue(endedByRemove!!.isEnded)
        assertEquals(2.toUByte(), decodeUwpFrame(core.pollNextTxFrame(22_001uL)!!.wireBytes).flags and 2.toUByte())
    }

    @Test
    fun ignoresNonZaloPackagesAndSafelyTruncatesMultiByteUtf8CallerTo47Bytes() {
        val otherApp = NotificationSnapshot(
            key = "0|com.example.chat|1|null|1000",
            packageName = "com.example.chat",
            title = "Người gọi",
            text = "Cuộc gọi đến",
            subText = null,
            category = NotificationSnapshot.CATEGORY_CALL,
            flags = NotificationSnapshot.FLAG_ONGOING_EVENT,
            usesChronometer = false,
            actionTitles = listOf("Nghe", "Từ chối"),
            postedAtMs = 13_000L,
        )
        assertTrue(classifier.classify(otherApp) is ZaloCallDecision.Ignored)

        val longCaller = otherApp.copy(
            packageName = "com.zing.zalo",
            title = "Nguyễn Văn Đệ Nhất Đường Hoàng Cầm Thủ Đức Việt Nam",
        )
        val res = classifier.classify(longCaller) as ZaloCallDecision.IncomingRinging
        assertTrue(res.alert.callerName.toByteArray(Charsets.UTF_8).size <= 47)
        assertFalse(res.alert.callerName.contains('\uFFFD'))
    }
}
