package vn.navi.features.search

import java.io.IOException
import kotlinx.coroutines.CancellationException
import vn.navi.core.NaviCoreGateway
import vn.navi.data.ApiException
import vn.navi.data.PlaceItem
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

data class SearchUiState(
    val query: String = "",
    val normalizedQuery: String = "",
    val items: List<PlaceItem> = emptyList(),
    val isLoading: Boolean = false,
    val usedOfflineFallback: Boolean = false,
    val error: LocalizedError? = null,
)

class SearchController(
    private val core: NaviCoreGateway,
    private val catalog: ErrorCatalog,
    private val searchFetcher: suspend (query: String, includeLegacy63: Boolean) -> List<PlaceItem>,
    private val clockMs: () -> Long = { System.currentTimeMillis() },
) {
    private data class CacheEntry(val savedAtMs: Long, val items: List<PlaceItem>)

    private val cacheLock = Any()
    private val lruCache = object : LinkedHashMap<String, CacheEntry>(MAX_CACHE_ENTRIES, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, CacheEntry>?): Boolean =
            size > MAX_CACHE_ENTRIES
    }

    @Volatile
    var state: SearchUiState = SearchUiState()
        private set

    suspend fun search(rawQuery: String, includeLegacy63: Boolean = true): SearchUiState {
        val trimmed = rawQuery.trim()
        if (trimmed.isEmpty()) {
            state = SearchUiState()
            return state
        }
        val normalized = core.normalizeVnQuery(trimmed)
        val cacheKey = "$normalized|$includeLegacy63"
        val now = clockMs()
        val cached = synchronized(cacheLock) { lruCache[cacheKey] }
        if (cached != null && (now - cached.savedAtMs) <= CACHE_TTL_MS) {
            state = SearchUiState(
                query = trimmed,
                normalizedQuery = normalized,
                items = cached.items,
                isLoading = false,
                usedOfflineFallback = false,
                error = null,
            )
            return state
        }
        return try {
            val items = searchFetcher(trimmed, includeLegacy63)
            synchronized(cacheLock) { lruCache[cacheKey] = CacheEntry(now, items) }
            state = SearchUiState(
                query = trimmed,
                normalizedQuery = normalized,
                items = items,
                isLoading = false,
                usedOfflineFallback = false,
                error = null,
            )
            state
        } catch (ce: CancellationException) {
            throw ce
        } catch (ex: ApiException) {
            val code = if (ex.httpStatus == 429) "SEARCH_RATE_LIMITED" else ex.errorCode
            state = SearchUiState(
                query = trimmed,
                normalizedQuery = normalized,
                items = cached?.items.orEmpty(),
                isLoading = false,
                usedOfflineFallback = ex.fallbackOffline || ex.httpStatus == 429,
                error = catalog.resolveOrFallback(code),
            )
            state
        } catch (_: IOException) {
            state = SearchUiState(
                query = trimmed,
                normalizedQuery = normalized,
                items = cached?.items.orEmpty(),
                isLoading = false,
                usedOfflineFallback = true,
                error = catalog.resolveOrFallback("SEARCH_OFFLINE_FALLBACK"),
            )
            state
        } catch (ex: Exception) {
            state = SearchUiState(
                query = trimmed,
                normalizedQuery = normalized,
                items = cached?.items.orEmpty(),
                isLoading = false,
                usedOfflineFallback = true,
                error = catalog.fromThrowable(ex),
            )
            state
        }
    }

    companion object {
        const val DEBOUNCE_MS = 320L
        const val CACHE_TTL_MS = 24L * 60L * 60L * 1_000L
        const val MAX_CACHE_ENTRIES = 64
    }
}
