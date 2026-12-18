package vn.navi.features.listeners

import java.text.Normalizer
import java.util.Locale

data class NotificationSnapshot(
    val key: String,
    val packageName: String,
    val title: String?,
    val text: String?,
    val subText: String?,
    val category: String?,
    val flags: Int,
    val usesChronometer: Boolean,
    val actionTitles: List<String>,
    val postedAtMs: Long,
    val hasCallStyleHints: Boolean = false,
) {
    companion object {
        const val FLAG_ONGOING_EVENT: Int = 0x00000002
        const val CATEGORY_CALL: String = "call"
        const val CATEGORY_NAVIGATION: String = "navigation"
        const val ZALO_PACKAGE: String = "com.zing.zalo"
        const val GMAPS_PACKAGE: String = "com.google.android.apps.maps"

        internal fun foldVn(raw: String?): String {
            if (raw.isNullOrBlank()) return ""
            val replaced = raw.replace('đ', 'd').replace('Đ', 'D')
            return Normalizer.normalize(replaced, Normalizer.Form.NFD)
                .replace(DIACRITICS_RE, "")
                .replace(WHITESPACE_RE, " ")
                .lowercase(Locale.ROOT)
                .trim()
        }

        private val DIACRITICS_RE = Regex("\\p{InCombiningDiacriticalMarks}+")
        private val WHITESPACE_RE = Regex("[\\s\\u00A0\\u2007\\u202F]+")
    }
}
