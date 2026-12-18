package vn.navi.features.billing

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
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import vn.navi.R
import vn.navi.features.errors.ErrorBanner
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun BillingScreen(
    state: BillingUiState,
    onActivateTrial: () -> Unit,
    onReloadOfferings: () -> Unit,
    onSelectOffering: (BillingOffering) -> Unit,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
    val distributionLabel = stringResource(R.string.distribution_label)

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = "Gói sử dụng ($distributionLabel)",
            style = MaterialTheme.typography.headlineSmall,
            softWrap = true,
        )

        Card(modifier = Modifier.fillMaxWidth()) {
            Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Dùng thử 7 ngày miễn phí (Không cần thẻ)", style = MaterialTheme.typography.titleMedium)
                val statusText = if (state.trialActive) {
                    "Đã kích hoạt dùng thử${state.trialExpiresAt?.let { " đến $it" }.orEmpty()}"
                } else {
                    "Mở toàn bộ tính năng 7 ngày, không khóa dịch vụ kiểm tra thiết bị."
                }
                Text(statusText, softWrap = true)
                Button(
                    onClick = onActivateTrial,
                    enabled = !state.trialActive,
                    modifier = Modifier
                        .fillMaxWidth()
                        .defaultMinSize(minWidth = minDp, minHeight = minDp),
                ) {
                    Text(if (state.trialActive) "Đang dùng thử" else "Kích hoạt dùng thử 7 ngày", softWrap = true)
                }
            }
        }

        state.error?.let { err ->
            ErrorBanner(error = err, onAction = onReloadOfferings)
        }

        state.offerings.forEach { offering ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(offering.titleVi, style = MaterialTheme.typography.titleMedium, softWrap = true)
                    Text(offering.subtitleVi, style = MaterialTheme.typography.bodyMedium, softWrap = true)
                    Text(offering.priceLabelVi, style = MaterialTheme.typography.labelLarge, softWrap = true)
                    OutlinedButton(
                        onClick = { onSelectOffering(offering) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minWidth = minDp, minHeight = minDp),
                    ) {
                        Text("Chọn gói này", softWrap = true)
                    }
                }
            }
        }
    }
}
