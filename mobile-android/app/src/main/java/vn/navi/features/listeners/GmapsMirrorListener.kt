package vn.navi.features.listeners

import java.util.Locale
import kotlin.math.roundToInt

data class GmapsMirrorSnapshot(
    val distanceMeters: Int?,
    val streetName: String,
    val maneuverHint: String,
    val isActiveNavigation: Boolean,
    val updatedAtMs: Long,
)

class GmapsMirrorListener(initialEnabled: Boolean = false) {
    private val lock = Any()
    private var activeNotificationKey: String? = null

    @Volatile
    var isEnabled: Boolean = initialEnabled
        private set

    @Volatile
    var latestSnapshot: GmapsMirrorSnapshot? = null
        private set

    fun setEnabled(enabled: Boolean) = synchronized(lock) {
        isEnabled = enabled
        if (!enabled) {
            activeNotificationKey = null
            latestSnapshot = null
        }
    }

    fun process(snapshot: NotificationSnapshot): GmapsMirrorSnapshot? = synchronized(lock) {
        if (!isEnabled) return@synchronized null
        if (snapshot.packageName != NotificationSnapshot.GMAPS_PACKAGE) return@synchronized null
        val isOngoing = (snapshot.flags and NotificationSnapshot.FLAG_ONGOING_EVENT) != 0
        if (!isOngoing) return@synchronized null
        if (snapshot.category != NotificationSnapshot.CATEGORY_NAVIGATION) return@synchronized null

        val foldedActions = snapshot.actionTitles.map { NotificationSnapshot.foldVn(it) }
        val hasExitAction = foldedActions.any { act ->
            act == "dung" || EXIT_ACTION_TOKENS.any { act.contains(it) }
        }
        if (!hasExitAction) return@synchronized null

        val foldedBody = NotificationSnapshot.foldVn(
            listOfNotNull(snapshot.title, snapshot.text, snapshot.subText).joinToString(" "),
        )
        if (GLANCEABLE_PREVIEW_TOKENS.any { foldedBody.contains(it) }) return@synchronized null

        val rawTitle = snapshot.title?.trim().orEmpty()
        val rawText = snapshot.text?.trim().orEmpty()
        val distanceMeters = parseDistanceMeters(rawTitle) ?: parseDistanceMeters(rawText)
        val streetName = rawText.ifBlank { rawTitle.ifBlank { "Đang dẫn đường" } }
        val result = GmapsMirrorSnapshot(
            distanceMeters = distanceMeters,
            streetName = streetName,
            maneuverHint = rawTitle.ifBlank { streetName },
            isActiveNavigation = true,
            updatedAtMs = snapshot.postedAtMs,
        )
        activeNotificationKey = snapshot.key
        latestSnapshot = result
        result
    }

    fun onNotificationRemoved(notificationKey: String) = synchronized(lock) {
        if (activeNotificationKey != null && activeNotificationKey == notificationKey) {
            activeNotificationKey = null
            latestSnapshot = null
        }
    }

    fun clear() = synchronized(lock) {
        activeNotificationKey = null
        latestSnapshot = null
    }

    private fun parseDistanceMeters(text: String): Int? {
        val match = DISTANCE_RE.find(text) ?: return null
        val rawNum = match.groupValues[1]
        val unit = match.groupValues[2].lowercase(Locale.ROOT)
        val parsed = if (unit == "m" && VN_THOUSANDS_RE.matches(rawNum)) {
            rawNum.replace(".", "").toDoubleOrNull()
        } else {
            rawNum.replace(',', '.').toDoubleOrNull()
        } ?: return null
        val meters = if (unit == "km") parsed * 1000.0 else parsed
        return meters.roundToInt().coerceAtLeast(0)
    }

    companion object {
        private val EXIT_ACTION_TOKENS = listOf("thoat", "exit", "ket thuc", "dung dan duong", "dung dieu huong")
        private val GLANCEABLE_PREVIEW_TOKENS = listOf(
            "xem truoc",
            "preview",
            "tuyen duong kha dung",
            "available routes",
        )
        private val VN_THOUSANDS_RE = Regex("^\\d{1,3}(?:\\.\\d{3})+$")
        private val DISTANCE_RE = Regex(
            "(\\d+(?:[.,]\\d+)?)[\\s\\u00A0\\u2007\\u202F]*(km|m)\\b",
            RegexOption.IGNORE_CASE,
        )
    }
}
