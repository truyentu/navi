package vn.navi.core

import vn.navi.core.mock.CallAlertInput
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.HapticSettings
import vn.navi.core.mock.NaviCoreSession
import vn.navi.core.mock.PersonalPinInput
import vn.navi.core.mock.RegulationNotice
import vn.navi.core.mock.RoutePlanResult
import vn.navi.core.mock.RouteRequest
import vn.navi.core.mock.SensorSample
import vn.navi.core.mock.SessionConfig
import vn.navi.core.mock.TripSnapshot
import vn.navi.core.mock.TxPacket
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
    fun pushSensorSample(sample: SensorSample)
    fun pushIncomingCall(call: CallAlertInput)
    fun setHapticSettings(settings: HapticSettings)
    fun addPersonalPin(pin: PersonalPinInput)
    fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice>
    fun pollNextTxFrame(nowMs: ULong): TxPacket?
    fun ackTxFrame(seq: UByte, nowMs: ULong)
    fun setDeviceToken(deviceToken: String)
}

class StubNaviCoreGateway(
    private val session: NaviCoreSession,
) : NaviCoreGateway {
    private val lock = Any()

    override fun parseShareLink(rawUrl: String): List<GeoPoint> = stubParseShareLink(rawUrl)

    override fun normalizeVnQuery(rawQuery: String): String = stubNormalizeVnQuery(rawQuery)

    override fun planRoute(request: RouteRequest): RoutePlanResult = synchronized(lock) { session.planRoute(request) }

    override fun startTrip(routeIndex: UInt): UShort = synchronized(lock) { session.startTrip(routeIndex) }

    override fun startFreeRide(): UShort = synchronized(lock) { session.startFreeRide() }

    override fun stopTrip() = synchronized(lock) { session.stopTrip() }

    override fun getTripSnapshot(): TripSnapshot = synchronized(lock) { session.getTripSnapshot() }

    override fun pushSensorSample(sample: SensorSample) = synchronized(lock) { session.pushSensorSample(sample) }

    override fun pushIncomingCall(call: CallAlertInput) = synchronized(lock) { session.pushIncomingCall(call) }

    override fun setHapticSettings(settings: HapticSettings) = synchronized(lock) { session.setHapticSettings(settings) }

    override fun addPersonalPin(pin: PersonalPinInput) = synchronized(lock) { session.addPersonalPin(pin) }

    override fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice> =
        synchronized(lock) { session.checkRouteRegulations(polyline6, epochSec) }

    override fun pollNextTxFrame(nowMs: ULong): TxPacket? = synchronized(lock) { session.pollNextTxFrame(nowMs) }

    override fun ackTxFrame(seq: UByte, nowMs: ULong) = synchronized(lock) { session.ackTxFrame(seq, nowMs) }

    override fun setDeviceToken(deviceToken: String) = synchronized(lock) { session.setDeviceToken(deviceToken) }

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
