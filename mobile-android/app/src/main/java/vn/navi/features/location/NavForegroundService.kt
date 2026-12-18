package vn.navi.features.location

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import android.os.IBinder
import androidx.core.app.ServiceCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import vn.navi.MainActivity
import vn.navi.NaviApp
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.TripState
import vn.navi.features.watch.WatchTransportCoordinator

class NavForegroundService : Service(), SensorEventListener {

    private var sensorManager: SensorManager? = null
    private var locationSource: DualStreamLocationSource? = null
    private var gnssBridge: GnssSensorFusionBridge? = null
    private var coreGateway: NaviCoreGateway? = null
    private var watchCoordinator: WatchTransportCoordinator? = null
    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var watchStopJob: Job? = null
    private var started: Boolean = false

    override fun onCreate() {
        super.onCreate()
        val app = application as? NaviApp ?: return
        gnssBridge = app.gnssBridge
        coreGateway = app.coreGateway
        watchCoordinator = app.watchCoordinator
        sensorManager = getSystemService(SensorManager::class.java)
        locationSource = FlavorLocationSourceFactory.create(this)
        ensureChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || intent.action == ACTION_STOP || gnssBridge == null) {
            stopSelf()
            return START_NOT_STICKY
        }
        val fgsType = resolveAllowedForegroundType(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && fgsType == 0) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!promoteForegroundSafe(fgsType)) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!started) {
            started = true
            registerSensors()
            val bridge = gnssBridge ?: return START_NOT_STICKY
            val coordinator = watchCoordinator
            coordinator?.syncTripState()
            watchStopJob?.cancel()
            watchStopJob = coordinator?.let { coord ->
                serviceScope.launch {
                    coord.watchStopEvents.collect { stopSelf() }
                }
            }
            if (coreGateway?.getTripSnapshot()?.state != TripState.NAVIGATING) {
                stopSelf()
                return START_NOT_STICKY
            }
            locationSource?.start(
                onFlpFix = { lat, lon, acc, bearing, ts ->
                    bridge.onFlp3DmaFix(lat, lon, acc, bearing, ts)
                    coordinator?.pumpTxOnce()
                },
                onGpsFix = { lat, lon, acc, doppler, bearing, ts ->
                    bridge.onGpsProviderFix(lat, lon, acc, doppler, bearing, ts)
                    coordinator?.pumpTxOnce()
                },
            )
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        started = false
        watchStopJob?.cancel()
        watchStopJob = null
        serviceScope.cancel()
        watchCoordinator?.syncTripState()
        sensorManager?.let { runCatching { it.unregisterListener(this) } }
        locationSource?.stop()
        runCatching { ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE) }
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onSensorChanged(event: SensorEvent) {
        val bridge = gnssBridge ?: return
        when (event.sensor.type) {
            Sensor.TYPE_PRESSURE -> if (event.values.isNotEmpty()) bridge.onPressureHpa(event.values[0])
            Sensor.TYPE_ACCELEROMETER -> if (event.values.size >= 3) {
                bridge.onAccelerometer(event.values[0], event.values[1], event.values[2])
            }
            Sensor.TYPE_GYROSCOPE -> if (event.values.size >= 3) {
                bridge.onGyroscope(event.values[0], event.values[1], event.values[2])
            }
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit

    private fun registerSensors() {
        val sm = sensorManager ?: return
        listOf(Sensor.TYPE_PRESSURE, Sensor.TYPE_ACCELEROMETER, Sensor.TYPE_GYROSCOPE).forEach { type ->
            val sensor = sm.getDefaultSensor(type) ?: return@forEach
            sm.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
        }
    }

    private fun promoteForegroundSafe(fgsType: Int): Boolean {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notif = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle("Navi đang dẫn đường")
            .setContentText("Đang đồng bộ định vị và đồng hồ")
            .setSmallIcon(android.R.drawable.ic_menu_compass)
            .setContentIntent(pending)
            .setOngoing(true)
            .build()
        return runCatching {
            ServiceCompat.startForeground(this, NOTIFICATION_ID, notif, fgsType)
            true
        }.getOrDefault(false)
    }

    private fun ensureChannel() {
        val nm = getSystemService(NotificationManager::class.java) ?: return
        nm.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Dẫn đường nền Navi", NotificationManager.IMPORTANCE_LOW),
        )
    }

    companion object {
        private const val CHANNEL_ID = "navi_nav_fgs"
        private const val NOTIFICATION_ID = 4102
        const val ACTION_START = "vn.navi.action.START_NAV_FGS"
        const val ACTION_STOP = "vn.navi.action.STOP_NAV_FGS"

        fun resolveAllowedForegroundType(context: Context): Int {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return 0
            var types = 0
            if (AndroidGpsLocationSource.hasLocationPermission(context)) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION
            }
            if (AndroidGpsLocationSource.hasConnectedDevicePermission(context)) {
                types = types or ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE
            }
            return types
        }

        fun canStartForeground(context: Context): Boolean =
            Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || resolveAllowedForegroundType(context) != 0

        fun startIntent(context: Context): Intent =
            Intent(context, NavForegroundService::class.java).setAction(ACTION_START)

        fun stopIntent(context: Context): Intent =
            Intent(context, NavForegroundService::class.java).setAction(ACTION_STOP)
    }
}
