package vn.navi.features.search

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.GeoPoint
import vn.navi.data.ApiException
import vn.navi.data.PlaceItem
import vn.navi.features.errors.ErrorCatalog

class SearchAndIntentTest {

    private lateinit var catalog: ErrorCatalog
    private lateinit var core: StubNaviCoreGateway

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
        core = StubNaviCoreGateway.createDefault()
    }

    @Test
    fun parsesGeoUriWithRfc5870ParamsAndCoordsInQuery() {
        val parser = NavIntentParser(core, catalog)
        val rfc = parser.parse(
            action = NavIntentParser.ACTION_VIEW,
            dataUri = "geo:10.8712,106.7689;u=35?q=189%2F11+Ho%C3%A0ng+C%E1%BA%A7m",
            sharedText = null,
        )
        assertTrue(rfc is ParsedNavIntent.Destination)
        val dest1 = rfc as ParsedNavIntent.Destination
        assertEquals(10.8712, dest1.point.lat, 1e-4)
        assertEquals(106.7689, dest1.point.lon, 1e-4)
        assertEquals("189/11 Hoàng Cầm", dest1.label)

        val gmapsCoordQ = parser.parse(
            action = NavIntentParser.ACTION_VIEW,
            dataUri = "geo:0,0?q=10.7736,106.7568(Th%E1%BA%A1nh+M%E1%BB%B9+L%E1%BB%A3i)",
            sharedText = null,
        )
        assertTrue(gmapsCoordQ is ParsedNavIntent.Destination)
        val dest2 = gmapsCoordQ as ParsedNavIntent.Destination
        assertEquals(10.7736, dest2.point.lat, 1e-4)
        assertEquals(106.7568, dest2.point.lon, 1e-4)
        assertEquals("Thạnh Mỹ Lợi", dest2.label)
    }

    @Test
    fun parsesGeoZeroZeroQueryAndRejectsBareNullIsland() {
        val parser = NavIntentParser(core, catalog)
        val query = parser.parse(
            action = NavIntentParser.ACTION_VIEW,
            dataUri = "geo:0,0?q=94%20Nguy%E1%BB%85n%20V%C4%83n%20K%E1%BB%89nh",
            sharedText = null,
        )
        assertEquals(ParsedNavIntent.SearchQuery("94 Nguyễn Văn Kỉnh"), query)

        val nullIsland = parser.parse(NavIntentParser.ACTION_VIEW, "geo:0,0", null)
        assertTrue(nullIsland is ParsedNavIntent.Invalid)
        assertEquals("ROUTE_NO_PATH", (nullIsland as ParsedNavIntent.Invalid).error.code)
    }

    @Test
    fun parsesGoogleMapsShareLinkStrippingTrailingPunctuation() {
        var capturedUrl: String? = null
        val spyCore = object : vn.navi.core.NaviCoreGateway by core {
            override fun parseShareLink(rawUrl: String): List<GeoPoint> {
                capturedUrl = rawUrl
                return core.parseShareLink(rawUrl)
            }
        }
        val parser = NavIntentParser(spyCore, catalog)
        val parsed = parser.parse(
            action = NavIntentParser.ACTION_SEND,
            dataUri = null,
            sharedText = "Xem tuyến (https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689).",
        )
        assertTrue(parsed is ParsedNavIntent.RoutePoints)
        assertEquals("https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689", capturedUrl)
    }

    @Test
    fun normalizesVnQueryCaches24hEvictsBeyond64AndKeepsDebounce320Ms() = runTest {
        assertEquals(320L, SearchController.DEBOUNCE_MS)
        var nowMs = 1_000L
        var apiCalls = 0
        val controller = SearchController(
            core = core,
            catalog = catalog,
            searchFetcher = { q, _ ->
                apiCalls++
                listOf(PlaceItem("id-$q", q, "TP. Hồ Chí Minh", null, 10.8, 106.7))
            },
            clockMs = { nowMs },
        )

        val first = controller.search("Đường Hoàng Cầm")
        assertEquals("duong hoang cam", first.normalizedQuery)
        assertEquals(1, apiCalls)

        nowMs += 60_000L
        controller.search("  đường hoàng cầm ")
        assertEquals(1, apiCalls)

        nowMs += SearchController.CACHE_TTL_MS + 1L
        controller.search("Đường Hoàng Cầm")
        assertEquals(2, apiCalls)

        for (i in 1..SearchController.MAX_CACHE_ENTRIES) {
            controller.search("place $i")
        }
        val callsBeforeRequery = apiCalls
        controller.search("Đường Hoàng Cầm")
        assertEquals(callsBeforeRequery + 1, apiCalls)
    }

    @Test
    fun maps429OfflineAndPropagatesCancellationException() = runTest {
        val rateLimited = SearchController(
            core = core,
            catalog = catalog,
            searchFetcher = { _, _ -> throw ApiException(429, "SEARCH_RATE_LIMITED", retryable = true, fallbackOffline = true) },
        )
        assertEquals("SEARCH_RATE_LIMITED", rateLimited.search("Hoàng Cầm").error?.code)

        val offline = SearchController(
            core = core,
            catalog = catalog,
            searchFetcher = { _, _ -> throw java.io.IOException("Airplane mode") },
        )
        assertEquals("SEARCH_OFFLINE_FALLBACK", offline.search("Hoàng Cầm").error?.code)

        val cancelling = SearchController(
            core = core,
            catalog = catalog,
            searchFetcher = { _, _ -> throw CancellationException("cancelled") },
        )
        try {
            cancelling.search("Hoàng Cầm")
            fail("CancellationException must propagate")
        } catch (_: CancellationException) {
            // Expected
        }
    }
}
