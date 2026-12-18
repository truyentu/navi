package vn.navi.core

import vn.navi.core.mock.BleV2Step2Verification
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
import vn.navi.core.mock.UwpFrame
import vn.navi.core.mock.WatchAction
import vn.navi.core.mock.decodeUwpFrame as stubDecodeUwpFrame
import vn.navi.core.mock.normalizeVnQuery as stubNormalizeVnQuery
import vn.navi.core.mock.parseShareLink as stubParseShareLink

interface NaviCoreGateway {
    fun decodeUwpFrame(raw: ByteArray): UwpFrame
    fun parseShareLink(rawUrl: String): List<GeoPoint>
    fun normalizeVnQuery(rawQuery: String): String
    fun planRoute(request: RouteRequest): RoutePlanResult
    fun startTrip(routeIndex: UInt): UShort
    fun startFreeRide(): UShort
    fun stopTrip()
    fun stopTripIfMatches(expectedTripId: UShort): Boolean
    fun getTripSnapshot(): TripSnapshot
    fun pushSensorSample(sample: SensorSample)
    fun pushIncomingCall(call: CallAlertInput)
    fun pushIncomingCallIfNavigating(call: CallAlertInput): Boolean
    fun setHapticSettings(settings: HapticSettings)
    fun addPersonalPin(pin: PersonalPinInput)
    fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice>
    fun handleWatchBytes(rawFrame: ByteArray): WatchAction?
    fun pollNextTxFrame(nowMs: ULong): TxPacket?
    fun ackTxFrame(seq: UByte, nowMs: ULong)
    fun setDeviceToken(deviceToken: String)
    fun bleV2StartAuth(phoneNonce16: ByteArray): ByteArray
    fun bleV2VerifyStep2Candidates(
        phoneNonce16: ByteArray,
        watchNonce16: ByteArray,
        watchHmac32: ByteArray,
        candidateKeys: List<ByteArray>,
    ): BleV2Step2Verification

    fun bleV2BuildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray
    fun bleV2EncryptFrame(plaintext: ByteArray): ByteArray
    fun bleV2DecryptFrame(ciphertext: ByteArray): ByteArray
    fun bleV2ShouldYieldIdle(nowMs: ULong): Boolean
}

class StubNaviCoreGateway(
    private val session: NaviCoreSession,
) : NaviCoreGateway {
    private val lock = Any()

    override fun decodeUwpFrame(raw: ByteArray): UwpFrame = stubDecodeUwpFrame(raw)

    override fun parseShareLink(rawUrl: String): List<GeoPoint> = stubParseShareLink(rawUrl)

    override fun normalizeVnQuery(rawQuery: String): String = stubNormalizeVnQuery(rawQuery)

    override fun planRoute(request: RouteRequest): RoutePlanResult = synchronized(lock) { session.planRoute(request) }

    override fun startTrip(routeIndex: UInt): UShort = synchronized(lock) { session.startTrip(routeIndex) }

    override fun startFreeRide(): UShort = synchronized(lock) { session.startFreeRide() }

    override fun stopTrip() = synchronized(lock) { session.stopTrip() }

    override fun stopTripIfMatches(expectedTripId: UShort): Boolean = synchronized(lock) {
        val snap = session.getTripSnapshot()
        if (snap.state == vn.navi.core.mock.TripState.NAVIGATING && snap.tripId == expectedTripId) {
            session.stopTrip()
            true
        } else {
            false
        }
    }

    override fun getTripSnapshot(): TripSnapshot = synchronized(lock) { session.getTripSnapshot() }

    override fun pushSensorSample(sample: SensorSample) = synchronized(lock) { session.pushSensorSample(sample) }

    override fun pushIncomingCall(call: CallAlertInput) = synchronized(lock) { session.pushIncomingCall(call) }

    override fun pushIncomingCallIfNavigating(call: CallAlertInput): Boolean = synchronized(lock) {
        if (session.getTripSnapshot().state != vn.navi.core.mock.TripState.NAVIGATING) return@synchronized false
        session.pushIncomingCall(call)
        true
    }

    override fun setHapticSettings(settings: HapticSettings) = synchronized(lock) { session.setHapticSettings(settings) }

    override fun addPersonalPin(pin: PersonalPinInput) = synchronized(lock) { session.addPersonalPin(pin) }

    override fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice> =
        synchronized(lock) { session.checkRouteRegulations(polyline6, epochSec) }

    override fun handleWatchBytes(rawFrame: ByteArray): WatchAction? =
        synchronized(lock) { session.handleWatchBytes(rawFrame) }

    override fun pollNextTxFrame(nowMs: ULong): TxPacket? = synchronized(lock) { session.pollNextTxFrame(nowMs) }

    override fun ackTxFrame(seq: UByte, nowMs: ULong) = synchronized(lock) { session.ackTxFrame(seq, nowMs) }

    override fun setDeviceToken(deviceToken: String) = synchronized(lock) { session.setDeviceToken(deviceToken) }

    override fun bleV2StartAuth(phoneNonce16: ByteArray): ByteArray =
        synchronized(lock) { session.bleV2StartAuth(phoneNonce16) }

    override fun bleV2VerifyStep2Candidates(
        phoneNonce16: ByteArray,
        watchNonce16: ByteArray,
        watchHmac32: ByteArray,
        candidateKeys: List<ByteArray>,
    ): BleV2Step2Verification = synchronized(lock) {
        session.bleV2VerifyStep2Candidates(phoneNonce16, watchNonce16, watchHmac32, candidateKeys)
    }

    override fun bleV2BuildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray =
        synchronized(lock) { session.bleV2BuildStep3(leastPrivilegeCapability, phoneName) }

    override fun bleV2EncryptFrame(plaintext: ByteArray): ByteArray =
        synchronized(lock) { session.bleV2EncryptFrame(plaintext) }

    override fun bleV2DecryptFrame(ciphertext: ByteArray): ByteArray =
        synchronized(lock) { session.bleV2DecryptFrame(ciphertext) }

    override fun bleV2ShouldYieldIdle(nowMs: ULong): Boolean =
        synchronized(lock) { session.bleV2ShouldYieldIdle(nowMs) }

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
