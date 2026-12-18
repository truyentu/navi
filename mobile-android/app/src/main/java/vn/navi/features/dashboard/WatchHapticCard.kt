package vn.navi.features.dashboard

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import vn.navi.core.mock.HapticPreset
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
internal fun WatchHapticCard(
    state: WatchDashboardState,
    stackVertically: Boolean,
    onSetMaster: (Boolean) -> Unit,
    onSelectPreset: (HapticPreset) -> Unit,
    onToggleChannel: (turns: Boolean, speedCam: Boolean, overSpeed: Boolean, calls: Boolean) -> Unit,
    onSetStrength: (Int) -> Unit,
    onAdjustCooldownS: (Int) -> Unit,
) {
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
    Card(modifier = Modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(
                text = "Ma trận Rung (cường độ ${state.hapticStrength}/3 • nghỉ ${state.hapticCooldownS}s)",
                style = MaterialTheme.typography.titleSmall,
                softWrap = true,
            )
            HapticSwitchRow("Bật rung cảnh báo tổng", state.hapticMasterEnabled, onSetMaster)

            val presets = listOf(
                HapticPreset.FULL to "Đầy đủ",
                HapticPreset.DRIVER_FOCUS to "Tài xế",
                HapticPreset.SPEED_CAM_ONLY to "Chỉ phạt nguội",
                HapticPreset.OFF to "Tắt rung",
            )
            val cols = if (stackVertically) 1 else 2
            presets.chunked(cols).forEach { rowItems ->
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    rowItems.forEach { (preset, label) ->
                        val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                        if (state.hapticPreset == preset) {
                            Button(onClick = { onSelectPreset(preset) }, modifier = mod) { Text(label, softWrap = true) }
                        } else {
                            OutlinedButton(onClick = { onSelectPreset(preset) }, modifier = mod) { Text(label, softWrap = true) }
                        }
                    }
                }
            }

            HapticSwitchRow("Kênh rung: Sắp rẽ", state.hapticTurnsEnabled) {
                onToggleChannel(it, state.hapticSpeedCamEnabled, state.hapticOverSpeedEnabled, state.hapticCallsEnabled)
            }
            HapticSwitchRow("Kênh rung: Camera phạt nguội", state.hapticSpeedCamEnabled) {
                onToggleChannel(state.hapticTurnsEnabled, it, state.hapticOverSpeedEnabled, state.hapticCallsEnabled)
            }
            HapticSwitchRow("Kênh rung: Quá tốc độ", state.hapticOverSpeedEnabled) {
                onToggleChannel(state.hapticTurnsEnabled, state.hapticSpeedCamEnabled, it, state.hapticCallsEnabled)
            }
            HapticSwitchRow("Kênh rung: Cuộc gọi Zalo đến", state.hapticCallsEnabled) {
                onToggleChannel(state.hapticTurnsEnabled, state.hapticSpeedCamEnabled, state.hapticOverSpeedEnabled, it)
            }

            (1..3).toList().chunked(if (stackVertically) 1 else 3).forEach { row ->
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { lvl ->
                        val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                        val label = when (lvl) {
                            1 -> "Nhẹ"
                            2 -> "Vừa"
                            else -> "Mạnh"
                        }
                        if (state.hapticStrength == lvl) {
                            Button(onClick = { onSetStrength(lvl) }, modifier = mod) { Text(label, softWrap = true) }
                        } else {
                            OutlinedButton(onClick = { onSetStrength(lvl) }, modifier = mod) { Text(label, softWrap = true) }
                        }
                    }
                }
            }

            val cdCols = if (stackVertically) 1 else 2
            listOf(
                ("Giảm nghỉ (≥15s)" to { onAdjustCooldownS(state.hapticCooldownS - 5) }),
                ("Tăng nghỉ (+5s)" to { onAdjustCooldownS(state.hapticCooldownS + 5) }),
            ).chunked(cdCols).forEach { row ->
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    row.forEach { (label, action) ->
                        OutlinedButton(
                            onClick = action,
                            modifier = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp),
                        ) { Text(label, softWrap = true) }
                    }
                }
            }
        }
    }
}

@Composable
private fun HapticSwitchRow(label: String, checked: Boolean, onCheckedChange: (Boolean) -> Unit) {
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
