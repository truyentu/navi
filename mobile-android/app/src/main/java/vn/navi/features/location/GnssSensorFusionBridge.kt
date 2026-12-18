package vn.navi.features.location

import kotlin.math.abs
import kotlin.math.sqrt
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.SensorSample
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

data class GnssBridgeState(
    val lastSample: SensorSample? = null,
    val weakSignalWarning: LocalizedError? = null,
    val lastDopplerSpeedMps: Float? = null,
    val lastPressureHpa: Float? = null,
    val maxSpeedKph: Float = 0f,
    val samplesPushed: Int = 0,
)

class GnssSensorFusionBridge(
    private val core: NaviCoreGateway,
    private val catalog: ErrorCatalog,
) {
    private val lock = Any()
    private val accelMagnitudes = ArrayDeque<Float>(ACCEL_WINDOW_SIZE)
    private var latestDopplerMps: Float? = null
    private var latestDopplerTsMs: Long = 0L
    private var latestFlpTsMs: Long = 0L
    private var latestPressureHpa: Float? = null
    private var latestGyroNorm: Float? = null
    private var latestAccelVar: Float? = null
    private val mutableState = MutableStateFlow(GnssBridgeState())

    val stateFlow: StateFlow<GnssBridgeState> = mutableState.asStateFlow()
    val state: GnssBridgeState get() = mutableState.value

    fun reset() = synchronized(lock) {
        accelMagnitudes.clear()
        latestDopplerMps = null
        latestDopplerTsMs = 0L
        latestFlpTsMs = 0L
        latestPressureHpa = null
        latestGyroNorm = null
        latestAccelVar = null
        mutableState.value = GnssBridgeState()
    }

    fun onPressureHpa(pressureHpa: Float) = synchronized(lock) {
        if (pressureHpa.isFinite() && pressureHpa > 0f) {
            latestPressureHpa = pressureHpa
        }
    }

    fun onAccelerometer(ax: Float, ay: Float, az: Float) = synchronized(lock) {
        if (!ax.isFinite() || !ay.isFinite() || !az.isFinite()) return@synchronized
        val mag = sqrt(ax * ax + ay * ay + az * az)
        if (accelMagnitudes.size >= ACCEL_WINDOW_SIZE) accelMagnitudes.removeFirst()
        accelMagnitudes.addLast(mag)
        if (accelMagnitudes.size >= 2) {
            val mean = accelMagnitudes.sum() / accelMagnitudes.size
            var acc = 0f
            for (v in accelMagnitudes) {
                val d = v - mean
                acc += d * d
            }
            latestAccelVar = acc / accelMagnitudes.size
        }
    }

    fun onGyroscope(gx: Float, gy: Float, gz: Float) = synchronized(lock) {
        if (!gx.isFinite() || !gy.isFinite() || !gz.isFinite()) return@synchronized
        latestGyroNorm = sqrt(gx * gx + gy * gy + gz * gz)
    }

    fun onGpsProviderFix(
        lat: Double,
        lon: Double,
        accuracyM: Float,
        dopplerSpeedMps: Float?,
        bearingDeg: Float?,
        timestampMs: Long,
    ): GnssBridgeState = synchronized(lock) {
        val validDoppler = dopplerSpeedMps?.takeIf { it.isFinite() && it >= 0f }
        if (validDoppler != null) {
            latestDopplerMps = validDoppler
            latestDopplerTsMs = timestampMs
        }
        val flpActive = latestFlpTsMs > 0L && abs(timestampMs - latestFlpTsMs) <= FLP_ACTIVE_WINDOW_MS
        if (flpActive) {
            val updated = state.copy(lastDopplerSpeedMps = validDoppler ?: state.lastDopplerSpeedMps)
            mutableState.value = updated
            return@synchronized updated
        }
        emitSample(lat, lon, accuracyM, validDoppler ?: freshDoppler(timestampMs), bearingDeg, timestampMs)
    }

    fun onFlp3DmaFix(
        lat: Double,
        lon: Double,
        accuracyM: Float,
        bearingDeg: Float?,
        timestampMs: Long,
    ): GnssBridgeState = synchronized(lock) {
        if (!isValidCoordinate(lat, lon)) return@synchronized state
        latestFlpTsMs = timestampMs
        emitSample(lat, lon, accuracyM, freshDoppler(timestampMs), bearingDeg, timestampMs)
    }

    private fun freshDoppler(nowMs: Long): Float? {
        val speed = latestDopplerMps ?: return null
        return if (abs(nowMs - latestDopplerTsMs) <= DOPPLER_STALE_MS) speed else null
    }

    private fun isValidCoordinate(lat: Double, lon: Double): Boolean =
        lat.isFinite() && lon.isFinite() && lat in -90.0..90.0 && lon in -180.0..180.0

    private fun emitSample(
        lat: Double,
        lon: Double,
        accuracyM: Float,
        dopplerSpeedMps: Float?,
        bearingDeg: Float?,
        timestampMs: Long,
    ): GnssBridgeState {
        if (!isValidCoordinate(lat, lon)) return state
        val safeAccuracy = if (accuracyM.isFinite() && accuracyM >= 0f) accuracyM else Float.MAX_VALUE
        val safeDoppler = dopplerSpeedMps?.takeIf { it.isFinite() && it >= 0f }
        val sample = SensorSample(
            timestampMs = timestampMs.coerceAtLeast(0L).toULong(),
            lat = lat,
            lon = lon,
            accuracyM = safeAccuracy,
            dopplerSpeedMps = safeDoppler,
            bearingDeg = bearingDeg?.takeIf { it.isFinite() },
            accelVar = latestAccelVar,
            gyroNorm = latestGyroNorm,
            pressureHpa = latestPressureHpa,
        )
        core.pushSensorSample(sample)
        val warning = if (safeAccuracy > WEAK_ACCURACY_M) catalog.resolveOrFallback("GNSS_SIGNAL_WEAK") else null
        val speedKph = (safeDoppler ?: 0f) * 3.6f
        val next = GnssBridgeState(
            lastSample = sample,
            weakSignalWarning = warning,
            lastDopplerSpeedMps = safeDoppler,
            lastPressureHpa = latestPressureHpa,
            maxSpeedKph = maxOf(state.maxSpeedKph, speedKph),
            samplesPushed = state.samplesPushed + 1,
        )
        mutableState.value = next
        return next
    }

    companion object {
        const val WEAK_ACCURACY_M: Float = 35f
        private const val DOPPLER_STALE_MS: Long = 3_000L
        private const val FLP_ACTIVE_WINDOW_MS: Long = 3_000L
        private const val ACCEL_WINDOW_SIZE: Int = 10
    }
}
