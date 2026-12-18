package vn.navi.features.location

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Looper
import androidx.core.content.ContextCompat

interface DualStreamLocationSource {
    fun start(
        onFlpFix: (lat: Double, lon: Double, accuracyM: Float, bearingDeg: Float?, tsMs: Long) -> Unit,
        onGpsFix: (lat: Double, lon: Double, accuracyM: Float, dopplerMps: Float?, bearingDeg: Float?, tsMs: Long) -> Unit,
    )

    fun stop()
}

class AndroidGpsLocationSource(
    private val context: Context,
) : DualStreamLocationSource {
    private var locationManager: LocationManager? = null
    private var listener: LocationListener? = null

    @SuppressLint("MissingPermission")
    override fun start(
        onFlpFix: (lat: Double, lon: Double, accuracyM: Float, bearingDeg: Float?, tsMs: Long) -> Unit,
        onGpsFix: (lat: Double, lon: Double, accuracyM: Float, dopplerMps: Float?, bearingDeg: Float?, tsMs: Long) -> Unit,
    ) {
        stop()
        if (!hasLocationPermission(context)) return
        val lm = context.getSystemService(LocationManager::class.java) ?: return
        val provider = when {
            hasFineLocationPermission(context) && lm.allProviders.contains(LocationManager.GPS_PROVIDER) ->
                LocationManager.GPS_PROVIDER
            lm.allProviders.contains(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> return
        }
        val gpsListener = LocationListener { loc: Location ->
            onGpsFix(
                loc.latitude,
                loc.longitude,
                loc.accuracy,
                if (loc.hasSpeed()) loc.speed else null,
                if (loc.hasBearing()) loc.bearing else null,
                loc.time.takeIf { it > 0L } ?: System.currentTimeMillis(),
            )
        }
        runCatching {
            lm.requestLocationUpdates(provider, GPS_MIN_INTERVAL_MS, 0f, gpsListener, Looper.getMainLooper())
            locationManager = lm
            listener = gpsListener
        }
    }

    override fun stop() {
        val lm = locationManager
        val l = listener
        if (lm != null && l != null) {
            runCatching { lm.removeUpdates(l) }
        }
        listener = null
        locationManager = null
    }

    companion object {
        private const val GPS_MIN_INTERVAL_MS: Long = 1_000L

        fun hasFineLocationPermission(context: Context): Boolean =
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED

        fun hasLocationPermission(context: Context): Boolean {
            val coarse = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION)
            return hasFineLocationPermission(context) || coarse == PackageManager.PERMISSION_GRANTED
        }

        fun hasConnectedDevicePermission(context: Context): Boolean =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S ||
                ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) ==
                PackageManager.PERMISSION_GRANTED
    }
}
