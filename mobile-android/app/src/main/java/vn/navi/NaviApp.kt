package vn.navi

import android.app.Application
import java.util.UUID
import org.maplibre.android.MapLibre
import vn.navi.core.NaviCoreGateway
import vn.navi.core.StubNaviCoreGateway
import vn.navi.data.NaviApiClient
import vn.navi.features.billing.BillingProvider
import vn.navi.features.billing.FlavorBillingFactory
import vn.navi.features.errors.ErrorCatalog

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
    }
}
