package vn.navi.features.diagnostics

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import vn.navi.features.location.AndroidGpsLocationSource

data class SystemPermissionSnapshot(
    val locationGranted: Boolean,
    val notificationAccessGranted: Boolean,
    val batteryUnrestricted: Boolean,
)

data class OemIntentTarget(
    val packageName: String,
    val className: String,
)

object OemDeepIntentResolver {
    fun inspectSystemPermissions(context: Context): SystemPermissionSnapshot {
        val location = AndroidGpsLocationSource.hasLocationPermission(context)
        val notif = runCatching {
            NotificationManagerCompat.getEnabledListenerPackages(context).contains(context.packageName)
        }.getOrDefault(false)
        val battery = runCatching {
            val pm = context.getSystemService(PowerManager::class.java)
            pm?.isIgnoringBatteryOptimizations(context.packageName) == true
        }.getOrDefault(false)
        return SystemPermissionSnapshot(
            locationGranted = location,
            notificationAccessGranted = notif,
            batteryUnrestricted = battery,
        )
    }

    fun candidateTargets(profile: OemProfile): List<OemIntentTarget> = when (profile) {
        OemProfile.HYPER_OS -> listOf(
            OemIntentTarget("com.miui.securitycenter", "com.miui.permcenter.autostart.AutoStartManagementActivity"),
            OemIntentTarget("com.miui.powerkeeper", "com.miui.powerkeeper.ui.HiddenAppsConfigActivity"),
        )
        OemProfile.ONE_UI -> listOf(
            OemIntentTarget("com.samsung.android.lool", "com.samsung.android.sm.battery.ui.BatteryActivity"),
            OemIntentTarget("com.samsung.android.sm_cn", "com.samsung.android.sm.ui.ram.AutoRunActivity"),
        )
        OemProfile.COLOR_OS -> listOf(
            OemIntentTarget("com.coloros.safecenter", "com.coloros.safecenter.permission.startup.StartupAppListActivity"),
            OemIntentTarget("com.oplus.battery", "com.oplus.powermanager.fuelgaue.PowerControlActivity"),
            OemIntentTarget("com.coloros.safecenter", "com.coloros.safecenter.startupapp.StartupAppListActivity"),
        )
        OemProfile.ORIGIN_OS -> listOf(
            OemIntentTarget("com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"),
            OemIntentTarget("com.vivo.permissionmanager", "com.vivo.permissionmanager.activity.BgStartUpManagerActivity"),
        )
        OemProfile.EMUI -> listOf(
            OemIntentTarget("com.huawei.systemmanager", "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity"),
            OemIntentTarget("com.huawei.systemmanager", "com.huawei.systemmanager.optimize.process.ProtectActivity"),
        )
        OemProfile.STOCK_ANDROID -> emptyList()
    }

    fun launchOemBackgroundSettings(context: Context, profile: OemProfile) {
        for (target in candidateTargets(profile)) {
            val intent = Intent().setComponent(ComponentName(target.packageName, target.className))
            if (runCatching { context.startActivity(intent); true }.getOrDefault(false)) return
        }
        val batterySettings = Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)
        if (runCatching { context.startActivity(batterySettings); true }.getOrDefault(false)) return
        val appDetails = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        )
        runCatching { context.startActivity(appDetails) }
    }
}
