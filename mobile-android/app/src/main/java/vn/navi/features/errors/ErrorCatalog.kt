package vn.navi.features.errors

import android.content.res.AssetManager
import java.net.SocketTimeoutException
import org.json.JSONObject
import vn.navi.core.mock.NaviError
import vn.navi.data.ApiException

data class LocalizedError(
    val code: String,
    val category: String,
    val severity: String,
    val fallbackOffline: Boolean,
    val retryable: Boolean,
    val titleVi: String,
    val messageVi: String,
    val actionVi: String,
    val ctaVi: String,
)

class ErrorCatalog private constructor(
    val schemaVersion: String,
    val locale: String,
    private val entries: Map<String, LocalizedError>,
) {
    val size: Int get() = entries.size
    val codes: Set<String> get() = entries.keys

    fun byCode(code: String): LocalizedError? = entries[code]

    fun resolveOrFallback(code: String): LocalizedError =
        entries[code] ?: entries[FALLBACK_CODE] ?: DEFAULT_FALLBACK

    fun fromNaviError(err: NaviError): LocalizedError {
        val code = when (err) {
            is NaviError.RouteNoPath -> "ROUTE_NO_PATH"
            is NaviError.NetServerError -> "NET_SERVER_ERROR"
            is NaviError.NetRateLimited -> "NET_RATE_LIMITED"
            is NaviError.NetTimeout -> "NET_TIMEOUT"
            is NaviError.NetTlsOrHttpError -> "NET_TLS_OR_HTTP_ERROR"
            is NaviError.BleAuthKeyRejected -> "BLE_AUTH_KEY_REJECTED"
            is NaviError.BleAuthKeyMasked -> "BLE_AUTH_KEY_MASKED"
            is NaviError.BleSessionHeldByCompanion -> "BLE_SESSION_HELD_BY_COMPANION"
            is NaviError.BleQueueFull -> "BLE_QUEUE_FULL"
            is NaviError.BleInstallPrepareTimeout -> "BLE_INSTALL_PREPARE_TIMEOUT"
            is NaviError.WatchAppOutdated -> "WATCH_APP_OUTDATED"
            is NaviError.WatchMapRenderError -> "WATCH_MAP_RENDER_ERROR"
            is NaviError.InvalidUwpFrame -> "INVALID_UWP_FRAME"
            is NaviError.InvalidDeviceProfile -> "INVALID_DEVICE_PROFILE"
            is NaviError.InvalidBleInput -> "INVALID_BLE_INPUT"
            is NaviError.OfflinePackCorrupt -> "OFFLINE_PACK_CORRUPT"
            is NaviError.AuthSessionExpired -> "AUTH_SESSION_EXPIRED"
        }
        return resolveOrFallback(code)
    }

    fun fromThrowable(throwable: Throwable): LocalizedError = when (throwable) {
        is NaviError -> fromNaviError(throwable)
        is ApiException -> resolveOrFallback(throwable.errorCode)
        is SocketTimeoutException -> resolveOrFallback("NET_TIMEOUT")
        else -> resolveOrFallback(FALLBACK_CODE)
    }

    companion object {
        const val FALLBACK_CODE = "NET_TLS_OR_HTTP_ERROR"

        private val DEFAULT_FALLBACK = LocalizedError(
            code = FALLBACK_CODE,
            category = "network",
            severity = "warning",
            fallbackOffline = true,
            retryable = true,
            titleVi = "Không thể kết nối máy chủ",
            messageVi = "Đường truyền mạng gặp sự cố tạm thời khi tải dữ liệu trực tuyến.",
            actionVi = "Kiểm tra kết nối hoặc dùng bản đồ ngoại tuyến rồi bấm thử lại.",
            ctaVi = "Thử lại",
        )

        fun fromJson(rawJson: String): ErrorCatalog {
            val root = JSONObject(rawJson)
            val version = root.getString("schema_version")
            val locale = root.getString("locale")
            val arr = root.getJSONArray("errors")
            val map = LinkedHashMap<String, LocalizedError>(arr.length())
            for (i in 0 until arr.length()) {
                val item = arr.getJSONObject(i)
                val entry = LocalizedError(
                    code = item.getString("code"),
                    category = item.getString("category"),
                    severity = item.getString("severity"),
                    fallbackOffline = item.getBoolean("fallback_offline"),
                    retryable = item.getBoolean("retryable"),
                    titleVi = item.getString("title_vi"),
                    messageVi = item.getString("message_vi"),
                    actionVi = item.getString("action_vi"),
                    ctaVi = item.getString("cta_vi"),
                )
                map[entry.code] = entry
            }
            return ErrorCatalog(version, locale, map)
        }

        fun fromAssets(assets: AssetManager, fileName: String = "error_catalog.json"): ErrorCatalog =
            assets.open(fileName).bufferedReader(Charsets.UTF_8).use { fromJson(it.readText()) }
    }
}
