package vn.navi.features.listeners

import android.app.Notification
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import vn.navi.NaviApp

class NaviNotificationListenerService : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        if (pkg != NotificationSnapshot.ZALO_PACKAGE && pkg != NotificationSnapshot.GMAPS_PACKAGE) return
        val app = application as? NaviApp ?: return
        val snapshot = toSnapshot(sbn)
        when (pkg) {
            NotificationSnapshot.ZALO_PACKAGE -> {
                app.zaloCallBridge.onNotificationPosted(snapshot, System.currentTimeMillis())
            }
            NotificationSnapshot.GMAPS_PACKAGE -> {
                app.gmapsMirrorListener.process(snapshot)
            }
        }
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification?) {
        if (sbn == null) return
        val pkg = sbn.packageName ?: return
        val app = application as? NaviApp ?: return
        when (pkg) {
            NotificationSnapshot.ZALO_PACKAGE -> {
                app.zaloCallBridge.onNotificationRemoved(sbn.key, System.currentTimeMillis())
            }
            NotificationSnapshot.GMAPS_PACKAGE -> {
                app.gmapsMirrorListener.onNotificationRemoved(sbn.key)
            }
        }
    }

    override fun onListenerDisconnected() {
        val app = application as? NaviApp
        app?.zaloCallBridge?.clearActiveCalls()
        app?.gmapsMirrorListener?.clear()
        super.onListenerDisconnected()
    }

    private fun toSnapshot(sbn: StatusBarNotification): NotificationSnapshot {
        val notif = sbn.notification
        val extras = notif.extras
        val actions = notif.actions?.mapNotNull { it.title?.toString() }.orEmpty()
        val callStyleHints = notif.category == Notification.CATEGORY_CALL || (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && extras != null && (
                extras.containsKey(Notification.EXTRA_ANSWER_INTENT) ||
                    extras.containsKey(Notification.EXTRA_DECLINE_INTENT) ||
                    extras.containsKey(Notification.EXTRA_CALL_PERSON)
                )
            )
        return NotificationSnapshot(
            key = sbn.key,
            packageName = sbn.packageName,
            title = extras?.getCharSequence(Notification.EXTRA_TITLE)?.toString(),
            text = extras?.getCharSequence(Notification.EXTRA_TEXT)?.toString(),
            subText = extras?.getCharSequence(Notification.EXTRA_SUB_TEXT)?.toString(),
            category = notif.category,
            flags = notif.flags,
            usesChronometer = extras?.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER, false) == true,
            actionTitles = actions,
            postedAtMs = sbn.postTime,
            hasCallStyleHints = callStyleHints,
        )
    }
}
