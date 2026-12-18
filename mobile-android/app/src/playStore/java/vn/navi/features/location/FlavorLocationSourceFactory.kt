package vn.navi.features.location

import android.annotation.SuppressLint
import android.content.Context
import android.os.Looper
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

class PlayFlpDualStreamLocationSource(
    private val context: Context,
) : DualStreamLocationSource {
    private val gpsFallback = AndroidGpsLocationSource(context)
    private var flpClient: FusedLocationProviderClient? = null
    private var flpCallback: LocationCallback? = null

    @SuppressLint("MissingPermission")
    override fun start(
        onFlpFix: (lat: Double, lon: Double, accuracyM: Float, bearingDeg: Float?, tsMs: Long) -> Unit,
        onGpsFix: (lat: Double, lon: Double, accuracyM: Float, dopplerMps: Float?, bearingDeg: Float?, tsMs: Long) -> Unit,
    ) {
        stop()
        if (!AndroidGpsLocationSource.hasLocationPermission(context)) return
        gpsFallback.start(onFlpFix, onGpsFix)
        runCatching {
            val client = LocationServices.getFusedLocationProviderClient(context)
            val request = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, FLP_INTERVAL_MS)
                .setMinUpdateIntervalMillis(FLP_MIN_INTERVAL_MS)
                .setMaxUpdateDelayMillis(0L)
                .build()
            val callback = object : LocationCallback() {
                override fun onLocationResult(result: LocationResult) {
                    val loc = result.lastLocation ?: return
                    onFlpFix(
                        loc.latitude,
                        loc.longitude,
                        loc.accuracy,
                        if (loc.hasBearing()) loc.bearing else null,
                        loc.time.takeIf { it > 0L } ?: System.currentTimeMillis(),
                    )
                }
            }
            client.requestLocationUpdates(request, callback, Looper.getMainLooper())
            flpClient = client
            flpCallback = callback
        }
    }

    override fun stop() {
        gpsFallback.stop()
        val client = flpClient
        val cb = flpCallback
        if (client != null && cb != null) {
            runCatching { client.removeLocationUpdates(cb) }
        }
        flpCallback = null
        flpClient = null
    }

    companion object {
        private const val FLP_INTERVAL_MS: Long = 1_000L
        private const val FLP_MIN_INTERVAL_MS: Long = 500L
    }
}

object FlavorLocationSourceFactory {
    fun create(context: Context): DualStreamLocationSource = PlayFlpDualStreamLocationSource(context)
}
