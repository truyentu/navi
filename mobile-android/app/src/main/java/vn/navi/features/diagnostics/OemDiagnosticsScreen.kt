package vn.navi.features.diagnostics

import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import vn.navi.features.errors.ErrorBanner
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun OemDiagnosticsScreen(
    state: OemDiagnosticsState,
    gmapsMirrorEnabled: Boolean,
    onRefreshSystemPermissions: (SystemPermissionSnapshot) -> Unit,
    onToggleGmapsMirror: (Boolean) -> Unit,
    onToggleBatteryUnrestricted: (Boolean) -> Unit,
    onToggleAssociatedLaunch: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val scroll = rememberScrollState()
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp

    val latestRefresh by rememberUpdatedState(onRefreshSystemPermissions)
    DisposableEffect(lifecycleOwner, context) {
        latestRefresh(OemDeepIntentResolver.inspectSystemPermissions(context))
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                latestRefresh(OemDeepIntentResolver.inspectSystemPermissions(context))
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose { lifecycleOwner.lifecycle.removeObserver(observer) }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = "Trung tâm Chẩn đoán (${state.profile.displayNameVi})",
            style = MaterialTheme.typography.headlineSmall,
            softWrap = true,
        )
        Text(
            text = if (state.isReady) {
                "Trạng thái: Sẵn sàng dẫn đường nền ổn định."
            } else {
                "Trạng thái: Cần hoàn tất các bước chạy nền bên dưới."
            },
            softWrap = true,
        )

        state.blockingError?.let { err ->
            ErrorBanner(
                error = err,
                onAction = { OemDeepIntentResolver.launchOemBackgroundSettings(context, state.profile) },
            )
        }

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Gương dẫn đường Google Maps (Tùy chọn)", style = MaterialTheme.typography.titleMedium, softWrap = true)
                ToggleDiagnosticRow(
                    label = "Bật gương dẫn đường (mặc định tắt, bỏ qua màn xem trước)",
                    checked = gmapsMirrorEnabled,
                    onCheckedChange = onToggleGmapsMirror,
                )
                ToggleDiagnosticRow(
                    label = "Đã tắt tối ưu pin cho Navi",
                    checked = state.batteryUnrestricted,
                    onCheckedChange = onToggleBatteryUnrestricted,
                )
                if (state.requiresAssociatedLaunch) {
                    ToggleDiagnosticRow(
                        label = "Đã bật Tự khởi chạy & Khởi chạy liên kết",
                        checked = state.associatedLaunchAllowed,
                        onCheckedChange = onToggleAssociatedLaunch,
                    )
                }
            }
        }

        state.stepsVi.forEach { step ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    val mark = if (step.completed) "[Xong]" else "[Cần bật]"
                    Text("$mark ${step.titleVi}", style = MaterialTheme.typography.titleSmall, softWrap = true)
                    Text(step.detailVi, style = MaterialTheme.typography.bodySmall, softWrap = true)
                }
            }
        }

        Button(
            onClick = { runCatching { context.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) } },
            modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
        ) {
            Text("Mở quyền Đọc thông báo", softWrap = true)
        }

        OutlinedButton(
            onClick = { OemDeepIntentResolver.launchOemBackgroundSettings(context, state.profile) },
            modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
        ) {
            Text("Mở Cài đặt Chạy nền theo máy (${state.profile.displayNameVi})", softWrap = true)
        }
    }
}

@Composable
private fun ToggleDiagnosticRow(
    label: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
) {
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = minDp)
            .toggleable(value = checked, role = Role.Switch, onValueChange = onCheckedChange),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(text = label, modifier = Modifier.weight(1f), softWrap = true)
        Switch(checked = checked, onCheckedChange = null)
    }
}
