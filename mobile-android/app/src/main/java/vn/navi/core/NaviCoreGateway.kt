package vn.navi.core

import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.NaviCoreSession
import vn.navi.core.mock.RegulationNotice
import vn.navi.core.mock.RoutePlanResult
import vn.navi.core.mock.RouteRequest
import vn.navi.core.mock.SessionConfig
import vn.navi.core.mock.TripSnapshot
import vn.navi.core.mock.normalizeVnQuery as stubNormalizeVnQuery
import vn.navi.core.mock.parseShareLink as stubParseShareLink

interface NaviCoreGateway {
    fun parseShareLink(rawUrl: String): List<GeoPoint>
    fun normalizeVnQuery(rawQuery: String): String
    fun planRoute(request: RouteRequest): RoutePlanResult
    fun startTrip(routeIndex: UInt): UShort
    fun startFreeRide(): UShort
    fun stopTrip()
    fun getTripSnapshot(): TripSnapshot
    fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice>
    fun setDeviceToken(deviceToken: String)
}

class StubNaviCoreGateway(
    private val session: NaviCoreSession,
) : NaviCoreGateway {

    override fun parseShareLink(rawUrl: String): List<GeoPoint> = stubParseShareLink(rawUrl)

    override fun normalizeVnQuery(rawQuery: String): String = stubNormalizeVnQuery(rawQuery)

    override fun planRoute(request: RouteRequest): RoutePlanResult = session.planRoute(request)

    override fun startTrip(routeIndex: UInt): UShort = session.startTrip(routeIndex)

    override fun startFreeRide(): UShort = session.startFreeRide()

    override fun stopTrip() = session.stopTrip()

    override fun getTripSnapshot(): TripSnapshot = session.getTripSnapshot()

    override fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice> =
        session.checkRouteRegulations(polyline6, epochSec)

    override fun setDeviceToken(deviceToken: String) = session.setDeviceToken(deviceToken)

    companion object {
        private const val DEFAULT_PROFILE_JSON = """{"model_id":"xiaomi.band9","archetype":"CAPSULE"}"""

        fun createDefault(
            apiBaseUrl: String = "http://127.0.0.1:8089",
            deviceToken: String = "android-local-dev-token",
        ): StubNaviCoreGateway = StubNaviCoreGateway(
            NaviCoreSession(
                SessionConfig(
                    apiBaseUrl = apiBaseUrl,
                    deviceToken = deviceToken,
                    deviceProfileJson = DEFAULT_PROFILE_JSON,
                ),
            ),
        )
    }
}
