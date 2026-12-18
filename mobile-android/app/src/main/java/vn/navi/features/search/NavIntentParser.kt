package vn.navi.features.search

import java.net.URLDecoder
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.NaviError
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

sealed class ParsedNavIntent {
    data class Destination(val point: GeoPoint, val label: String?) : ParsedNavIntent()
    data class RoutePoints(val points: List<GeoPoint>) : ParsedNavIntent()
    data class SearchQuery(val query: String) : ParsedNavIntent()
    data class Invalid(val error: LocalizedError) : ParsedNavIntent()
    data object None : ParsedNavIntent()
}

class NavIntentParser(
    private val core: NaviCoreGateway,
    private val catalog: ErrorCatalog,
) {
    fun parse(action: String?, dataUri: String?, sharedText: String?): ParsedNavIntent {
        val rawUri = dataUri?.trim().orEmpty()
        if (action == ACTION_VIEW && rawUri.isNotEmpty()) {
            return parseUri(rawUri)
        }
        val rawShare = sharedText?.trim().orEmpty()
        if (action == ACTION_SEND && rawShare.isNotEmpty()) {
            val urlMatch = HTTP_URL_RE.find(rawShare)?.value?.trimEnd(*TRAILING_PUNCT)
            if (!urlMatch.isNullOrEmpty()) return parseExternalLink(urlMatch)
            if (rawShare.startsWith("geo:", ignoreCase = true)) return parseGeoUri(rawShare)
            return ParsedNavIntent.SearchQuery(rawShare)
        }
        return ParsedNavIntent.None
    }

    private fun parseUri(uri: String): ParsedNavIntent = when {
        uri.startsWith("geo:", ignoreCase = true) -> parseGeoUri(uri)
        uri.startsWith("http://", ignoreCase = true) || uri.startsWith("https://", ignoreCase = true) ->
            parseExternalLink(uri)
        else -> ParsedNavIntent.Invalid(catalog.resolveOrFallback("ROUTE_NO_PATH"))
    }

    private fun parseGeoUri(geoUri: String): ParsedNavIntent {
        val body = geoUri.substringAfter(':')
        val coordPart = body.substringBefore('?').substringBefore(';').trim()
        val queryPart = body.substringAfter('?', "")
        val label = extractQueryParam(queryPart, "q")
        val coords = coordPart.split(',')
        if (coords.size < 2) {
            return ParsedNavIntent.Invalid(catalog.resolveOrFallback("ROUTE_NO_PATH"))
        }
        val lat = coords[0].trim().toDoubleOrNull()
        val lon = coords[1].trim().toDoubleOrNull()
        if (lat == null || lon == null || lat !in -90.0..90.0 || lon !in -180.0..180.0) {
            return ParsedNavIntent.Invalid(catalog.resolveOrFallback("ROUTE_NO_PATH"))
        }
        if (lat == 0.0 && lon == 0.0) {
            if (label.isNullOrBlank()) {
                return ParsedNavIntent.Invalid(catalog.resolveOrFallback("ROUTE_NO_PATH"))
            }
            parseCoordLabelQuery(label)?.let { return it }
            return ParsedNavIntent.SearchQuery(label)
        }
        return ParsedNavIntent.Destination(GeoPoint(lat, lon), label)
    }

    private fun parseCoordLabelQuery(query: String): ParsedNavIntent.Destination? {
        val match = COORD_IN_QUERY_RE.matchEntire(query.trim()) ?: return null
        val lat = match.groupValues[1].toDoubleOrNull() ?: return null
        val lon = match.groupValues[2].toDoubleOrNull() ?: return null
        if (lat !in -90.0..90.0 || lon !in -180.0..180.0) return null
        val label = match.groupValues[3].trim().takeIf { it.isNotEmpty() }
        return ParsedNavIntent.Destination(GeoPoint(lat, lon), label)
    }

    private fun parseExternalLink(url: String): ParsedNavIntent = try {
        val points = core.parseShareLink(url)
        if (points.isEmpty()) {
            ParsedNavIntent.Invalid(catalog.resolveOrFallback("ROUTE_NO_PATH"))
        } else {
            ParsedNavIntent.RoutePoints(points)
        }
    } catch (err: NaviError) {
        ParsedNavIntent.Invalid(catalog.fromNaviError(err))
    } catch (ex: Exception) {
        ParsedNavIntent.Invalid(catalog.fromThrowable(ex))
    }

    private fun extractQueryParam(query: String, key: String): String? {
        if (query.isBlank()) return null
        for (pair in query.split('&')) {
            val idx = pair.indexOf('=')
            val k = if (idx >= 0) pair.substring(0, idx) else pair
            if (k == key && idx >= 0) {
                val raw = pair.substring(idx + 1)
                return runCatching { URLDecoder.decode(raw, "UTF-8") }.getOrDefault(raw).trim().takeIf { it.isNotEmpty() }
            }
        }
        return null
    }

    companion object {
        const val ACTION_VIEW = "android.intent.action.VIEW"
        const val ACTION_SEND = "android.intent.action.SEND"
        private val HTTP_URL_RE = Regex("https?://\\S+")
        private val TRAILING_PUNCT = charArrayOf('.', ',', ')', ']', '}', ';', ':', '!', '?', '"', '\'', '>')
        private val COORD_IN_QUERY_RE = Regex("^(-?\\d+(?:\\.\\d+)?),\\s*(-?\\d+(?:\\.\\d+)?)(?:\\(([^)]*)\\))?$")
    }
}
