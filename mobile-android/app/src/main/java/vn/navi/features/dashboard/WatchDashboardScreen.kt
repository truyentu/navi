package vn.navi.features.dashboard

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import vn.navi.core.mock.HapticPreset
import vn.navi.features.errors.ErrorBanner
import vn.navi.features.onboarding.OnboardingLayoutSpec
import vn.navi.features.watch.WatchVendor

@Composable
fun WatchDashboardScreen(
    state: WatchDashboardState,
    onSelectStyle: (WatchDisplayStyle) -> Unit,
    onSelectSleepMode: (WatchSleepMode) -> Unit,
    onAdjustClockPx: (Int) -> Unit,
    onAdjustStreetPx: (Int) -> Unit,
    onSelectRouteColor: (Int) -> Unit,
    onSelectRotation: (Int) -> Unit,
    onSetHapticMaster: (Boolean) -> Unit,
    onSelectHapticPreset: (HapticPreset) -> Unit,
    onToggleHapticChannels: (Boolean, Boolean, Boolean, Boolean) -> Unit,
    onSetHapticStrength: (Int) -> Unit,
    onAdjustCooldownS: (Int) -> Unit,
    onManualPing: () -> Unit,
    onYieldBle: () -> Unit,
    onSelectVendor: (WatchVendor) -> Unit = {},
    onClearStuckSession: () -> Unit = onYieldBle,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    val spec = OnboardingLayoutSpec.forFontScale(LocalDensity.current.fontScale)
    val stack = spec.stackActionButtonsVertically
    val minDp = spec.minTouchTargetDp.dp
    val colorName = WatchDashboardState.ROUTE_COLORS_LABEL_VI.getOrElse(state.routeColorIndex) { "Xanh dương" }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(spec.contentPaddingDp.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Card(
            modifier = Modifier.fillMaxWidth(),
            colors = CardDefaults.cardColors(containerColor = Color(0xFF0A111D)),
        ) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(state.connectedModelName, style = MaterialTheme.typography.titleMedium, color = Color.White, softWrap = true)
                Text(
                    text = "Pin ${state.watchBatteryPct}% • Trống ${state.freeStorageMb} MB • App v${state.watchAppVersion}",
                    color = Color(0xFFCBD5E1),
                    softWrap = true,
                )
                Text(
                    text = "Xem trước: ${state.style.labelVi} • Tuyến $colorName • Xoay ${state.rotationDeg}° • Giờ ${state.clockPx}px / Đường ${state.streetPx}px",
                    color = Color(0xFF00E5FF),
                    softWrap = true,
                )
                if (state.sleepMode == WatchSleepMode.AUTO_ECO) {
                    Text(state.ecoHintVi, color = Color(0xFF00E676), softWrap = true)
                }
            }
        }

        state.connectionError?.let { err ->
            ErrorBanner(
                error = err,
                onAction = {
                    when (err.code) {
                        "HUAWEI_UPDATING_STUCK", "BLE_QUEUE_FULL", "INVALID_BLE_INPUT" -> onClearStuckSession()
                        else -> onManualPing()
                    }
                },
            )
        }

        state.statusNoticeVi?.let { notice ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Text(notice, modifier = Modifier.padding(12.dp), softWrap = true)
            }
        }

        val cols = if (stack) 1 else 2
        Text("Kênh kết nối đồng hồ tách rời", style = MaterialTheme.typography.titleSmall)
        WatchVendor.entries.chunked(cols).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                rowItems.forEach { vendor ->
                    val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                    if (state.activeVendor == vendor) Button(onClick = { onSelectVendor(vendor) }, modifier = mod) { Text(vendor.labelVi, softWrap = true) }
                    else OutlinedButton(onClick = { onSelectVendor(vendor) }, modifier = mod) { Text(vendor.labelVi, softWrap = true) }
                }
            }
        }
        Text("Kiểu hiển thị trên đồng hồ", style = MaterialTheme.typography.titleSmall)
        WatchDisplayStyle.entries.chunked(cols).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                rowItems.forEach { item ->
                    val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                    if (state.style == item) Button(onClick = { onSelectStyle(item) }, modifier = mod) { Text(item.labelVi, softWrap = true) }
                    else OutlinedButton(onClick = { onSelectStyle(item) }, modifier = mod) { Text(item.labelVi, softWrap = true) }
                }
            }
        }

        Text("Chế độ màn hình AMOLED", style = MaterialTheme.typography.titleSmall)
        WatchSleepMode.entries.chunked(cols).forEach { rowItems ->
            Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                rowItems.forEach { mode ->
                    val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                    if (state.sleepMode == mode) Button(onClick = { onSelectSleepMode(mode) }, modifier = mod) { Text(mode.labelVi, softWrap = true) }
                    else OutlinedButton(onClick = { onSelectSleepMode(mode) }, modifier = mod) { Text(mode.labelVi, softWrap = true) }
                }
            }
        }

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Tùy chỉnh Chữ, Màu nét tuyến & Xoay (khóa vùng an toàn)", style = MaterialTheme.typography.titleSmall, softWrap = true)
                listOf("Giờ − (${state.clockPx}px)" to { onAdjustClockPx(state.clockPx - 2) }, "Giờ +" to { onAdjustClockPx(state.clockPx + 2) })
                    .chunked(cols).forEach { row ->
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            row.forEach { (l, act) ->
                                OutlinedButton(onClick = act, modifier = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)) { Text(l, softWrap = true) }
                            }
                        }
                    }
                listOf("Đường − (${state.streetPx}px)" to { onAdjustStreetPx(state.streetPx - 2) }, "Đường +" to { onAdjustStreetPx(state.streetPx + 2) })
                    .chunked(cols).forEach { row ->
                        Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            row.forEach { (l, act) ->
                                OutlinedButton(onClick = act, modifier = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)) { Text(l, softWrap = true) }
                            }
                        }
                    }
                val rotCols = if (stack) 2 else 4
                listOf(0, 90, 180, 270).chunked(rotCols).forEach { row ->
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        row.forEach { deg ->
                            val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                            if (state.rotationDeg == deg) Button(onClick = { onSelectRotation(deg) }, modifier = mod) { Text("${deg}°") }
                            else OutlinedButton(onClick = { onSelectRotation(deg) }, modifier = mod) { Text("${deg}°") }
                        }
                    }
                }
                Text("Màu nét tuyến đường", style = MaterialTheme.typography.labelLarge)
                WatchDashboardState.ROUTE_COLORS_LABEL_VI.indices.chunked(if (stack) 2 else 3).forEach { row ->
                    Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        row.forEach { idx ->
                            val label = WatchDashboardState.ROUTE_COLORS_LABEL_VI[idx]
                            val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                            if (state.routeColorIndex == idx) Button(onClick = { onSelectRouteColor(idx) }, modifier = mod) { Text(label, softWrap = true) }
                            else OutlinedButton(onClick = { onSelectRouteColor(idx) }, modifier = mod) { Text(label, softWrap = true) }
                        }
                    }
                }
            }
        }

        WatchHapticCard(
            state = state,
            stackVertically = stack,
            onSetMaster = onSetHapticMaster,
            onSelectPreset = onSelectHapticPreset,
            onToggleChannel = onToggleHapticChannels,
            onSetStrength = onSetHapticStrength,
            onAdjustCooldownS = onAdjustCooldownS,
        )

        Button(
            onClick = onManualPing,
            modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
        ) { Text("Kiểm tra kết nối đồng hồ (${state.foregroundPingCount})", softWrap = true) }

        OutlinedButton(
            onClick = onYieldBle,
            modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
        ) { Text("Trả kết nối cho ứng dụng đồng hồ", softWrap = true) }
    }
}
