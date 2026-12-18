package vn.navi.features.listeners

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GmapsMirrorListenerTest {

    @Test
    fun defaultsToOptInDisabledAndIgnoresAllNotificationsUntilEnabled() {
        val listener = GmapsMirrorListener()
        assertFalse("GMaps Mirror MUST default to OFF (Opt-In)", listener.isEnabled)
        assertNull(listener.process(activeGmapsNotification()))
    }

    @Test
    fun rejectsGlanceablePreviewsNonOngoingAndNonExitVietnameseActions() {
        val listener = GmapsMirrorListener(initialEnabled = true)

        assertNull(
            listener.process(
                activeGmapsNotification(
                    text = "Xem trước tuyến • 15 phút (6,4 km)",
                    actionTitles = listOf("Bắt đầu"),
                ),
            ),
        )
        assertNull(listener.process(activeGmapsNotification(category = "status", actionTitles = listOf("Thoát"))))
        assertNull(listener.process(activeGmapsNotification(flags = 0, actionTitles = listOf("Thoát điều hướng"))))
        assertNull(
            listener.process(
                activeGmapsNotification(
                    title = "Xem trước lộ trình",
                    text = "Glanceable preview",
                    actionTitles = listOf("Thoát"),
                ),
            ),
        )
        // "Sử dụng" / "Dùng tuyến này" must NEVER match exit action after VN diacritic folding.
        assertNull(
            listener.process(
                activeGmapsNotification(actionTitles = listOf("Sử dụng", "Dùng tuyến này")),
            ),
        )
    }

    @Test
    fun parsesAsciiNbspThousandsMetersAndKilometersOnActiveNavigation() {
        val listener = GmapsMirrorListener(initialEnabled = true)

        val nbspMeters = listener.process(
            activeGmapsNotification(
                title = "180\u00A0m · Rẽ trái",
                text = "Vào đường Hoàng Cầm, Thủ Đức",
                actionTitles = listOf("Thoát điều hướng"),
            ),
        )
        assertEquals(180, nbspMeters?.distanceMeters)

        val vnThousands = listener.process(
            activeGmapsNotification(
                title = "1.200\u00A0m • Đi thẳng",
                text = "Xa lộ Hà Nội",
                actionTitles = listOf("Thoát"),
            ),
        )
        assertEquals(1200, vnThousands?.distanceMeters)

        val kmNbsp = listener.process(
            activeGmapsNotification(
                title = "1,2\u00A0km • Đi thẳng",
                text = "Xa lộ Hà Nội",
                actionTitles = listOf("Exit navigation"),
            ),
        )
        assertEquals(1200, kmNbsp?.distanceMeters)
        assertTrue(kmNbsp!!.isActiveNavigation)
    }

    @Test
    fun removesSnapshotOnlyWhenMatchingActiveNotificationKey() {
        val listener = GmapsMirrorListener(initialEnabled = true)
        val active = activeGmapsNotification(key = "0|com.google.android.apps.maps|200|nav|1000")
        assertNotNull(listener.process(active))

        // Dismissing an unrelated Maps notification (traffic/review) must NOT clear active nav!
        listener.onNotificationRemoved("0|com.google.android.apps.maps|999|review|1000")
        assertNotNull(listener.latestSnapshot)

        listener.onNotificationRemoved(active.key)
        assertNull(listener.latestSnapshot)
    }

    private fun activeGmapsNotification(
        key: String = "0|com.google.android.apps.maps|200|null|1000",
        title: String = "250 m · Rẽ phải",
        text: String = "Nguyễn Văn Kỉnh",
        category: String = NotificationSnapshot.CATEGORY_NAVIGATION,
        flags: Int = NotificationSnapshot.FLAG_ONGOING_EVENT,
        actionTitles: List<String> = listOf("Thoát"),
    ): NotificationSnapshot = NotificationSnapshot(
        key = key,
        packageName = NotificationSnapshot.GMAPS_PACKAGE,
        title = title,
        text = text,
        subText = null,
        category = category,
        flags = flags,
        usesChronometer = false,
        actionTitles = actionTitles,
        postedAtMs = 20_000L,
    )
}
