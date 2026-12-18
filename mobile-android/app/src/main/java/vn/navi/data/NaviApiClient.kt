package vn.navi.data

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.RouteCandidate
import vn.navi.core.mock.RouteStep
import vn.navi.core.mock.TravelMode

data class PlaceItem(
    val id: String,
    val name: String,
    val province34: String,
    val legacyProvince63: String?,
    val lat: Double,
    val lon: Double,
)

data class TrialTokenResult(
    val accessToken: String,
    val refreshToken: String,
    val trialExpiresAt: String?,
)

class ApiException(
    val httpStatus: Int,
    val errorCode: String,
    val retryable: Boolean,
    val fallbackOffline: Boolean,
    val upstreamCode: Int? = null,
    val retryAfterS: Int? = null,
) : Exception(errorCode)

class NaviApiClient(
    private val baseUrl: String,
    private val deviceToken: String,
    private val connectTimeoutMs: Int = 2_500,
    private val readTimeoutMs: Int = 3_500,
) {
    suspend fun computeRoute(
        origin: GeoPoint,
        destination: GeoPoint,
        mode: TravelMode,
        viaPoints: List<GeoPoint> = emptyList(),
        preferMainRoads: Boolean = false,
        anti442Tier: Int = 1,
    ): List<RouteCandidate> = withContext(Dispatchers.IO) {
        val body = JSONObject().apply {
            put("origin", JSONObject().put("lat", origin.lat).put("lon", origin.lon))
            put("destination", JSONObject().put("lat", destination.lat).put("lon", destination.lon))
            if (viaPoints.isNotEmpty()) {
                val viaArr = JSONArray()
                viaPoints.take(MAX_VIA_POINTS).forEach { pt ->
                    viaArr.put(JSONObject().put("lat", pt.lat).put("lon", pt.lon))
                }
                put("via_points", viaArr)
            }
            put("mode", mode.toWireMode())
            put("prefer_main_roads", preferMainRoads)
            put("anti_442_tier", anti442Tier)
        }
        val json = executeJson("POST", "/v1/route", body.toString(), coroutineContext[Job])
        val routes = json.getJSONArray("routes")
        buildList(routes.length()) {
            for (i in 0 until routes.length()) {
                val r = routes.getJSONObject(i)
                add(
                    RouteCandidate(
                        index = i.toUInt(),
                        distanceM = r.getInt("distance_m").coerceAtLeast(0).toUInt(),
                        durationS = r.getInt("duration_s").coerceAtLeast(0).toUInt(),
                        polyline6 = r.getString("polyline6"),
                        steps = parseSteps(r.getJSONArray("steps")),
                        hasLastMileWalk = r.optBoolean("has_last_mile_walk", false),
                        lastMileWalkM = r.optInt("last_mile_walk_m", 0)
                            .coerceIn(0, UShort.MAX_VALUE.toInt()).toUShort(),
                        usedOfflineEngine = false,
                        regulations = emptyList(),
                    ),
                )
            }
        }
    }

    suspend fun searchPlaces(
        query: String,
        lat: Double? = null,
        lon: Double? = null,
        limit: Int = 5,
        includeLegacy63: Boolean = true,
    ): List<PlaceItem> = withContext(Dispatchers.IO) {
        val params = buildString {
            append("q=").append(URLEncoder.encode(query, "UTF-8"))
            append("&limit=").append(limit.coerceIn(1, 20))
            append("&include_legacy_63=").append(includeLegacy63)
            if (lat != null && lon != null) append("&lat=").append(lat).append("&lon=").append(lon)
        }
        val json = executeJson("GET", "/v1/search?$params", null, coroutineContext[Job])
        val items = json.getJSONArray("items")
        buildList(items.length()) {
            for (i in 0 until items.length()) {
                val item = items.getJSONObject(i)
                add(
                    PlaceItem(
                        id = item.getString("id"),
                        name = item.getString("name"),
                        province34 = item.getString("province_34"),
                        legacyProvince63 = item.optNullableString("legacy_province_63"),
                        lat = item.getDouble("lat"),
                        lon = item.getDouble("lon"),
                    ),
                )
            }
        }
    }

    suspend fun startNonIapTrial(
        deviceId: String,
        platform: String,
        accountId: String? = null,
    ): TrialTokenResult = withContext(Dispatchers.IO) {
        val body = JSONObject().apply {
            put("device_id", deviceId)
            put("platform", platform)
            if (!accountId.isNullOrBlank()) put("account_id", accountId)
        }
        val json = executeJson("POST", "/v1/auth/trial", body.toString(), coroutineContext[Job])
        TrialTokenResult(
            accessToken = json.getString("access_token"),
            refreshToken = json.getString("refresh_token"),
            trialExpiresAt = json.optNullableString("trial_expires_at"),
        )
    }

    private fun parseSteps(arr: JSONArray): List<RouteStep> = buildList(arr.length()) {
        for (i in 0 until arr.length()) {
            val s = arr.getJSONObject(i)
            val loc = s.getJSONObject("location")
            add(
                RouteStep(
                    maneuverId = s.getInt("maneuver_id").coerceIn(0, 255).toUByte(),
                    roundaboutExit = s.optInt("roundabout_exit", 0).coerceIn(0, 255).toUByte(),
                    distanceM = s.getInt("distance_m").coerceAtLeast(0).toUInt(),
                    streetName = s.getString("street_name"),
                    location = GeoPoint(loc.getDouble("lat"), loc.getDouble("lon")),
                ),
            )
        }
    }

    private fun executeJson(
        method: String,
        pathAndQuery: String,
        requestBody: String?,
        job: Job?,
    ): JSONObject {
        val url = URL("${baseUrl.trimEnd('/')}$pathAndQuery")
        val conn = (url.openConnection() as HttpURLConnection).apply {
            requestMethod = method
            connectTimeout = connectTimeoutMs
            readTimeout = readTimeoutMs
            setRequestProperty("Accept", "application/json")
            setRequestProperty("X-Device-Token", deviceToken)
            if (requestBody != null) {
                doOutput = true
                setRequestProperty("Content-Type", "application/json; charset=utf-8")
            }
        }
        val cancelHandle = job?.invokeOnCompletion { if (it is CancellationException) runCatching { conn.disconnect() } }
        try {
            if (requestBody != null) {
                conn.outputStream.use { it.write(requestBody.toByteArray(Charsets.UTF_8)) }
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val text = stream?.use { readBoundedUtf8(it) }.orEmpty()
            if (code in 200..299) {
                return try {
                    JSONObject(text)
                } catch (_: JSONException) {
                    throw ApiException(code, "NET_TLS_OR_HTTP_ERROR", retryable = true, fallbackOffline = true)
                }
            }
            val errJson = runCatching { JSONObject(text) }.getOrNull()
            val defaultRetry = code >= 500 || code == 429
            throw ApiException(
                httpStatus = code,
                errorCode = errJson?.optNullableString("error_code") ?: defaultErrorCode(code),
                retryable = errJson?.optBoolean("retryable", defaultRetry) ?: defaultRetry,
                fallbackOffline = errJson?.optBoolean("fallback_offline", defaultRetry) ?: defaultRetry,
                upstreamCode = errJson?.optInt("upstream_code", -1)?.takeIf { it >= 0 },
                retryAfterS = errJson?.optInt("retry_after_s", -1)?.takeIf { it >= 0 },
            )
        } catch (ex: IOException) {
            if (job?.isCancelled == true) throw CancellationException("HTTP request cancelled", ex)
            throw ex
        } finally {
            cancelHandle?.dispose()
            conn.disconnect()
        }
    }

    private fun readBoundedUtf8(input: InputStream): String {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(8_192)
        var total = 0
        while (true) {
            val n = input.read(buf)
            if (n <= 0) break
            total += n
            if (total > MAX_RESPONSE_BYTES) throw IOException("Response exceeds max allowed size")
            out.write(buf, 0, n)
        }
        return out.toString("UTF-8")
    }

    private fun JSONObject.optNullableString(key: String): String? =
        if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }

    private fun defaultErrorCode(status: Int): String = when {
        status == 401 -> "AUTH_SESSION_EXPIRED"
        status == 429 -> "NET_RATE_LIMITED"
        status in 500..599 -> "NET_SERVER_ERROR"
        else -> "NET_TLS_OR_HTTP_ERROR"
    }

    private fun TravelMode.toWireMode(): String = when (this) {
        TravelMode.MOTORCYCLE -> "motorcycle"
        TravelMode.CAR -> "car"
        TravelMode.WALK -> "walk"
    }

    companion object {
        private const val MAX_RESPONSE_BYTES = 1_048_576
        private const val MAX_VIA_POINTS = 20
    }
}
