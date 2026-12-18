package vn.navi

import android.app.Application
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import org.maplibre.android.MapLibre
import vn.navi.core.NaviCoreGateway
import vn.navi.core.StubNaviCoreGateway
import vn.navi.data.NaviApiClient
import vn.navi.features.billing.BillingProvider
import vn.navi.features.billing.FlavorBillingFactory
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.journal.RideJournalRepository
import vn.navi.features.journal.SqliteRideJournalRepository
import vn.navi.features.listeners.GmapsMirrorListener
import vn.navi.features.listeners.ZaloCallAlertBridge
import vn.navi.features.listeners.ZaloIncomingClassifier
import vn.navi.features.location.GnssSensorFusionBridge
import vn.navi.features.watch.WatchTransportCoordinator

class NaviApp : Application() {
    lateinit var deviceId: String
        private set
    lateinit var errorCatalog: ErrorCatalog
        private set
    lateinit var coreGateway: NaviCoreGateway
        private set
    lateinit var apiClient: NaviApiClient
        private set
    lateinit var billingProvider: BillingProvider
        private set
    lateinit var gnssBridge: GnssSensorFusionBridge
        private set
    lateinit var zaloCallBridge: ZaloCallAlertBridge
        private set
    lateinit var gmapsMirrorListener: GmapsMirrorListener
        private set
    lateinit var rideJournalRepository: RideJournalRepository
        private set
    lateinit var watchCoordinator: WatchTransportCoordinator
        private set
    private val watchTxScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onCreate() {
        super.onCreate()
        runCatching { MapLibre.getInstance(this) }
        deviceId = loadOrCreateDeviceId()
        errorCatalog = ErrorCatalog.fromAssets(assets)
        val deviceToken = "navi-${BuildConfig.DISTRIBUTION_FLAVOR}-$deviceId"
        coreGateway = StubNaviCoreGateway.createDefault(
            apiBaseUrl = BuildConfig.API_BASE_URL,
            deviceToken = deviceToken,
        )
        apiClient = NaviApiClient(
            baseUrl = BuildConfig.API_BASE_URL,
            deviceToken = deviceToken,
        )
        billingProvider = FlavorBillingFactory.create(this, errorCatalog)
        gnssBridge = GnssSensorFusionBridge(coreGateway, errorCatalog)
        watchCoordinator = WatchTransportCoordinator.createDefault(this, coreGateway, errorCatalog)
        zaloCallBridge = ZaloCallAlertBridge(
            classifier = ZaloIncomingClassifier(),
            core = coreGateway,
            onlyWhenNavigating = true,
        ) {
            watchTxScope.launch { watchCoordinator.pumpTxOnce() }
        }
        gmapsMirrorListener = GmapsMirrorListener(initialEnabled = false)
        rideJournalRepository = SqliteRideJournalRepository(this)
    }

    fun isPolicyAccepted(): Boolean =
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE).getBoolean(KEY_POLICY_ACCEPTED, false)

    fun savePolicyAccepted(accepted: Boolean) {
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .edit()
            .putBoolean(KEY_POLICY_ACCEPTED, accepted)
            .apply()
    }

    private fun loadOrCreateDeviceId(): String {
        val prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
        val existing = prefs.getString(KEY_DEVICE_ID, null)
        if (!existing.isNullOrBlank()) return existing
        val created = UUID.randomUUID().toString()
        prefs.edit().putString(KEY_DEVICE_ID, created).apply()
        return created
    }

    companion object {
        private const val PREFS_NAME = "navi_device_prefs"
        private const val KEY_DEVICE_ID = "device_id"
        private const val KEY_POLICY_ACCEPTED = "policy_accepted"
    }
}
