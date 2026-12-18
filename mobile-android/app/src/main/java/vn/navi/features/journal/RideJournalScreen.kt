package vn.navi.features.journal

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun RideJournalScreen(
    state: RideJournalUiState,
    onExportGpx: (String) -> Unit,
    onRecordSampleRide: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
    val totalKm = state.totalDistanceM / 1000.0

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text("Nhật ký Hành trình (Lưu cục bộ)", style = MaterialTheme.typography.headlineSmall, softWrap = true)

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text("Tổng chuyến: ${state.rides.size} • Quãng đường: ${"%.1f".format(totalKm)} km", softWrap = true)
                Text("Camera phạt nguội đã qua: ${state.totalSpeedCamsPassed}", softWrap = true)
            }
        }

        if (state.rides.isEmpty()) {
            Text("Chưa có chuyến đi nào được lưu. Kết thúc một chuyến dẫn đường hoặc ghi mẫu thử bên dưới.", softWrap = true)
            OutlinedButton(
                onClick = onRecordSampleRide,
                modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
            ) {
                Text("Lưu chuyến thử nghiệm", softWrap = true)
            }
        }

        state.rides.forEach { ride ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(ride.title, style = MaterialTheme.typography.titleMedium, softWrap = true)
                    val km = ride.distanceM / 1000.0
                    Text(
                        text = "${"%.1f".format(km)} km • TB ${"%.0f".format(ride.avgSpeedKph)} km/h • Tối đa ${"%.0f".format(ride.maxSpeedKph)} km/h",
                        softWrap = true,
                    )
                    Text(
                        text = "Camera đã qua: ${ride.speedCamsPassed} • Ước tính nhiên liệu: ${ride.estimatedFuelVnd} đ",
                        style = MaterialTheme.typography.bodySmall,
                        softWrap = true,
                    )
                    Button(
                        onClick = { onExportGpx(ride.id) },
                        modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
                    ) {
                        Text("Xuất tệp GPX", softWrap = true)
                    }
                }
            }
        }

        state.lastExportedGpx?.let { gpx ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text("Đã xuất GPX 1.1 (${gpx.length} ký tự)", style = MaterialTheme.typography.titleSmall)
                    Text(gpx.take(220), style = MaterialTheme.typography.bodySmall)
                }
            }
        }
    }
}
