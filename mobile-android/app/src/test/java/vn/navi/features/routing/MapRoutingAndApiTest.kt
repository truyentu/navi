package vn.navi.features.routing

import java.net.InetAddress
import java.net.ServerSocket
import java.util.concurrent.Executors
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.runTest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.TravelMode
import vn.navi.core.mock.TripState
import vn.navi.data.NaviApiClient
import vn.navi.features.errors.ErrorCatalog

class MapRoutingAndApiTest {

    private lateinit var serverSocket: ServerSocket
    private val executor = Executors.newSingleThreadExecutor()
    private lateinit var baseUrl: String
    private lateinit var catalog: ErrorCatalog
    private lateinit var core: StubNaviCoreGateway

    @Volatile private var running: Boolean = true
    @Volatile private var nextRouteStatus: Int = 200
    @Volatile private var nextRouteBody: String = DEFAULT_ROUTE_OK
    @Volatile private var lastDeviceTokenHeader: String? = null
    @Volatile private var lastRequestBody: String = ""

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
        core = StubNaviCoreGateway.createDefault()
        serverSocket = ServerSocket(0, 16, InetAddress.getByName("127.0.0.1"))
        baseUrl = "http://127.0.0.1:${serverSocket.localPort}"
        executor.execute { serveLoop() }
    }

    @After
    fun tearDown() {
        running = false
        runCatching { serverSocket.close() }
        executor.shutdownNow()
    }

    private fun readHttpLine(input: java.io.InputStream): String? {
        val buf = java.io.ByteArrayOutputStream()
        var b = input.read()
        if (b == -1) return null
        while (b != -1) {
            if (b == '\n'.code) break
            if (b != '\r'.code) buf.write(b)
            b = input.read()
        }
        return buf.toString("UTF-8")
    }

    private fun serveLoop() {
        while (running) {
            val socket = runCatching { serverSocket.accept() }.getOrNull() ?: break
            socket.use { s ->
                val inp = s.getInputStream()
                val reqLine = readHttpLine(inp) ?: return@use
                val path = reqLine.split(" ").getOrNull(1).orEmpty().substringBefore("?")
                var contentLen = 0
                while (true) {
                    val line = readHttpLine(inp) ?: break
                    if (line.isEmpty()) break
                    val idx = line.indexOf(':')
                    if (idx > 0) {
                        val name = line.substring(0, idx).trim()
                        val value = line.substring(idx + 1).trim()
                        if (name.equals("X-Device-Token", ignoreCase = true)) lastDeviceTokenHeader = value
                        if (name.equals("Content-Length", ignoreCase = true)) contentLen = value.toIntOrNull() ?: 0
                    }
                }
                if (contentLen > 0) {
                    val bodyBytes = ByteArray(contentLen)
                    var read = 0
                    while (read < contentLen) {
                        val n = inp.read(bodyBytes, read, contentLen - read)
                        if (n <= 0) break
                        read += n
                    }
                    lastRequestBody = String(bodyBytes, 0, read, Charsets.UTF_8)
                }
                val (status, body) = when (path) {
                    "/v1/route" -> nextRouteStatus to nextRouteBody
                    "/v1/search" -> 200 to SEARCH_NULL_LEGACY_OK
                    "/v1/auth/trial" -> 200 to TRIAL_OK
                    else -> 404 to """{"error_code":"NET_TLS_OR_HTTP_ERROR","retryable":false,"fallback_offline":true}"""
                }
                val payload = body.toByteArray(Charsets.UTF_8)
                val hdr = "HTTP/1.1 $status OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: ${payload.size}\r\nConnection: close\r\n\r\n"
                s.getOutputStream().apply { write(hdr.toByteArray(Charsets.US_ASCII)); write(payload); flush() }
            }
        }
    }

    @Test
    fun computesRouteWithViaPointsDeviceTokenAndTripControls() = runTest {
        val api = NaviApiClient(baseUrl = baseUrl, deviceToken = "dev-token-android-01")
        val controller = MapRoutingController(core = core, api = api, catalog = catalog, workDispatcher = Dispatchers.Unconfined)
        val via = listOf(GeoPoint(10.8200, 106.7300))

        val state = controller.planRoute(
            origin = GeoPoint(10.7769, 106.7009),
            destination = GeoPoint(10.8712, 106.7689),
            viaPoints = via,
            mode = TravelMode.MOTORCYCLE,
        )
        assertEquals("dev-token-android-01", lastDeviceTokenHeader)
        assertTrue("Request must serialize via_points", lastRequestBody.contains("via_points"))
        assertEquals(2, state.candidates.size)
        assertFalse(state.usedOfflineFallback)
        assertEquals(TripState.NAVIGATING, controller.startNavigation(0u).tripSnapshot?.state)
        assertEquals(TripState.IDLE, controller.stopNavigation().tripSnapshot?.state)
    }

    @Test
    fun fallsBackOfflineUnder200MsOn503AndCaptivePortalHtml() = runTest {
        nextRouteStatus = 503
        nextRouteBody = """{"error_code":"NET_SERVER_ERROR","retryable":true,"fallback_offline":true}"""
        val api = NaviApiClient(baseUrl = baseUrl, deviceToken = "dev-token-android-01")
        val controller = MapRoutingController(core = core, api = api, catalog = catalog, workDispatcher = Dispatchers.Unconfined)

        // Warm HttpURLConnection / JSON classes once before measuring steady-state fallback latency
        val s503 = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        assertTrue(s503.usedOfflineFallback)
        assertEquals("ROUTE_OFFLINE_FALLBACK", s503.bannerError?.code)

        val t0 = System.nanoTime()
        val s503Warm = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        val elapsedMs = (System.nanoTime() - t0) / 1_000_000L
        assertTrue("Offline fallback must complete < 200ms, took ${elapsedMs}ms", elapsedMs < 200L)
        assertTrue(s503Warm.usedOfflineFallback)
        assertEquals("ROUTE_OFFLINE_FALLBACK", s503Warm.bannerError?.code)

        nextRouteStatus = 200
        nextRouteBody = "<html><body>Captive Wi-Fi Portal</body></html>"
        val sHtml = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        assertTrue(sHtml.usedOfflineFallback)
        assertEquals("ROUTE_OFFLINE_FALLBACK", sHtml.bannerError?.code)
    }

    @Test
    fun handles400NoPathEmpty400EmptyRoutesAndPersistentDismissError() = runTest {
        val api = NaviApiClient(baseUrl = baseUrl, deviceToken = "dev-token-android-01")
        val controller = MapRoutingController(core = core, api = api, catalog = catalog, workDispatcher = Dispatchers.Unconfined)

        nextRouteStatus = 400
        nextRouteBody = """{"error_code":"ROUTE_NO_PATH","upstream_code":442,"retryable":false,"fallback_offline":false}"""
        val noPath442 = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        assertFalse(noPath442.usedOfflineFallback)
        assertTrue(noPath442.candidates.isEmpty())
        assertEquals("ROUTE_NO_PATH", noPath442.bannerError?.code)

        nextRouteStatus = 400
        nextRouteBody = ""
        val empty400 = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        assertFalse(empty400.usedOfflineFallback)
        assertTrue(empty400.candidates.isEmpty())
        assertEquals("NET_TLS_OR_HTTP_ERROR", empty400.bannerError?.code)

        controller.dismissError()
        assertNull(controller.selectMode(TravelMode.CAR).bannerError)

        nextRouteStatus = 200
        nextRouteBody = """{"routes":[]}"""
        val noRoutes = controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
        assertEquals("ROUTE_NO_PATH", noRoutes.bannerError?.code)
    }

    @Test
    fun parsesJsonNullLegacyProvinceAndPropagatesCancellation() = runTest {
        val api = NaviApiClient(baseUrl = baseUrl, deviceToken = "dev-token-android-01")
        val places = api.searchPlaces("Hoang Cam", includeLegacy63 = true)
        assertEquals(1, places.size)
        assertNull(places.first().legacyProvince63)

        val trial = api.startNonIapTrial(deviceId = "android-dev-0001", platform = "android_gms")
        assertTrue(trial.accessToken.startsWith("mock-acc-"))

        val cancellingCore = object : vn.navi.core.NaviCoreGateway by core {
            override fun checkRouteRegulations(polyline6: String, epochSec: Long) = throw CancellationException("cancelled")
        }
        nextRouteStatus = 200
        nextRouteBody = DEFAULT_ROUTE_OK
        val controller = MapRoutingController(cancellingCore, api, catalog, workDispatcher = Dispatchers.Unconfined)
        try {
            controller.planRoute(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
            fail("CancellationException must propagate")
        } catch (_: CancellationException) {
            // Expected
        }
    }

    companion object {
        private const val SEARCH_NULL_LEGACY_OK = """{"items":[{"id":"vn-hcm-01","name":"189/11 Hoàng Cầm","province_34":"TP. Hồ Chí Minh","legacy_province_63":null,"lat":10.8712,"lon":106.7689}]}"""
        private const val TRIAL_OK = """{"access_token":"mock-acc-dev12345","refresh_token":"mock-ref-dev12345","trial_expires_at":"2026-12-25T23:59:59Z"}"""
        private const val DEFAULT_ROUTE_OK = """{"routes":[
            {"distance_m":6400,"duration_s":920,"polyline6":"_p~iF~ps|U_ulLnnqC","has_last_mile_walk":true,"last_mile_walk_m":45,
             "steps":[{"maneuver_id":3,"roundabout_exit":0,"distance_m":180,"street_name":"189/11 Hoàng Cầm","location":{"lat":10.8712,"lon":106.7689}}]},
            {"distance_m":7100,"duration_s":1050,"polyline6":"_p~iF~ps|U_aaAaaA","has_last_mile_walk":false,"last_mile_walk_m":0,
             "steps":[{"maneuver_id":1,"roundabout_exit":0,"distance_m":1200,"street_name":"Xa lộ Hà Nội","location":{"lat":10.8100,"lon":106.7500}}]}
        ]}"""
    }
}
