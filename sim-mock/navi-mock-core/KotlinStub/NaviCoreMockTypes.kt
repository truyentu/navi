// Frozen UniFFI UDL types for Kotlin stub with ByteArray value equality (M0-U4).

package vn.navi.core.mock

sealed class NaviError(message: String) : Exception(message) {
    class RouteNoPath : NaviError("ROUTE_NO_PATH"); class NetServerError : NaviError("NET_SERVER_ERROR")
    class NetRateLimited : NaviError("NET_RATE_LIMITED"); class NetTimeout : NaviError("NET_TIMEOUT")
    class NetTlsOrHttpError : NaviError("NET_TLS_OR_HTTP_ERROR"); class BleAuthKeyRejected : NaviError("BLE_AUTH_KEY_REJECTED")
    class BleAuthKeyMasked : NaviError("BLE_AUTH_KEY_MASKED"); class BleSessionHeldByCompanion : NaviError("BLE_SESSION_HELD_BY_COMPANION")
    class BleQueueFull : NaviError("BLE_QUEUE_FULL"); class BleInstallPrepareTimeout : NaviError("BLE_INSTALL_PREPARE_TIMEOUT")
    class WatchAppOutdated : NaviError("WATCH_APP_OUTDATED"); class WatchMapRenderError : NaviError("WATCH_MAP_RENDER_ERROR")
    class InvalidUwpFrame : NaviError("INVALID_UWP_FRAME"); class InvalidDeviceProfile : NaviError("INVALID_DEVICE_PROFILE")
    class InvalidBleInput : NaviError("INVALID_BLE_INPUT"); class OfflinePackCorrupt : NaviError("OFFLINE_PACK_CORRUPT")
    class AuthSessionExpired : NaviError("AUTH_SESSION_EXPIRED")
}

enum class TravelMode { MOTORCYCLE, CAR, WALK }
enum class TripState { IDLE, ROUTING, NAVIGATING, ARRIVED }
enum class TxPriority { P0_CRITICAL, P1_LATEST_TELEMETRY, P2_PREEMPTIBLE_MAP }
enum class HapticPreset { OFF, FULL, DRIVER_FOCUS, SPEED_CAM_ONLY }

data class GeoPoint(val lat: Double, val lon: Double)
data class SessionConfig(val apiBaseUrl: String, val deviceToken: String, val deviceProfileJson: String)
data class WatchAction(val tripId: UShort, val eventType: UByte, val param1: UShort, val param2: UShort, val watchBatPct: UByte, val rssiNeg: UByte)
data class RegulationNotice(val code: String, val severity: UByte, val summaryVi: String, val activeNow: Boolean)
data class RouteStep(val maneuverId: UByte, val roundaboutExit: UByte, val distanceM: UInt, val streetName: String, val location: GeoPoint)
data class RoutePlanResult(val candidates: List<RouteCandidate>, val servedOffline: Boolean)
data class PersonalPinInput(val lat: Double, val lon: Double, val camType: UByte, val speedLimitKph: UByte?, val headingDeg: UShort?)

data class UwpFrame(val msgType: UByte, val seq: UByte, val flags: UByte, val payload: ByteArray) {
    override fun equals(other: Any?): Boolean = other is UwpFrame && msgType == other.msgType && seq == other.seq && flags == other.flags && payload.contentEquals(other.payload)
    override fun hashCode(): Int = (((msgType.hashCode() * 31 + seq.hashCode()) * 31 + flags.hashCode()) * 31 + payload.contentHashCode())
}

data class TxPacket(val priority: TxPriority, val seq: UByte, val wireBytes: ByteArray) {
    override fun equals(other: Any?): Boolean = other is TxPacket && priority == other.priority && seq == other.seq && wireBytes.contentEquals(other.wireBytes)
    override fun hashCode(): Int = ((priority.hashCode() * 31 + seq.hashCode()) * 31 + wireBytes.contentHashCode())
}

data class BleV2Step2Verification(val matched: Boolean, val matchedCandidateIdx: UInt?, val sessionEncKey: ByteArray?, val sessionDecKey: ByteArray?) {
    override fun equals(other: Any?): Boolean = other is BleV2Step2Verification && matched == other.matched && matchedCandidateIdx == other.matchedCandidateIdx && sessionEncKey.contentEquals(other.sessionEncKey) && sessionDecKey.contentEquals(other.sessionDecKey)
    override fun hashCode(): Int = (((matched.hashCode() * 31 + (matchedCandidateIdx?.hashCode() ?: 0)) * 31 + (sessionEncKey?.contentHashCode() ?: 0)) * 31 + (sessionDecKey?.contentHashCode() ?: 0))
}

data class RouteRequest(
    val origin: GeoPoint, val destination: GeoPoint, val viaPoints: List<GeoPoint>,
    val mode: TravelMode, val preferMainRoads: Boolean, val headingDeg: UShort?, val allowOfflineFallback: Boolean,
)

data class RouteCandidate(
    val index: UInt, val distanceM: UInt, val durationS: UInt, val polyline6: String,
    val steps: List<RouteStep>, val hasLastMileWalk: Boolean, val lastMileWalkM: UShort,
    val usedOfflineEngine: Boolean, val regulations: List<RegulationNotice>,
)

data class SensorSample(
    val timestampMs: ULong, val lat: Double, val lon: Double, val accuracyM: Float,
    val dopplerSpeedMps: Float?, val bearingDeg: Float?, val accelVar: Float?,
    val gyroNorm: Float?, val pressureHpa: Float?,
)

data class TripSnapshot(
    val state: TripState, val tripId: UShort, val snappedLat: Double, val snappedLon: Double,
    val headingDeg: UShort, val speedKphX10: UShort, val speedLimitKph: UByte, val speedLimitVerified: Boolean,
    val camType: UByte, val camDistM: UShort, val zoneFlags: UByte, val maneuverId: UByte,
    val maneuverDistM: UInt, val etaMin: UShort, val totalRemHm: UShort, val streetName: String, val watchDetached: Boolean,
)

data class CallAlertInput(
    val callId: UShort, val appId: UByte, val callerName: String,
    val isRinging: Boolean, val isEnded: Boolean, val isVideoCall: Boolean,
)

data class HapticSettings(
    val preset: HapticPreset, val masterEnabled: Boolean, val turnsEnabled: Boolean,
    val speedcamEnabled: Boolean, val overspeedEnabled: Boolean, val callsEnabled: Boolean,
    val strengthLevel: UByte, val cooldownS: UByte,
)
