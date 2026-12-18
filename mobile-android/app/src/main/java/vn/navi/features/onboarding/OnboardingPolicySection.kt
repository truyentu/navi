package vn.navi.features.onboarding

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Card
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp

@Composable
internal fun OfflinePolicyConsentSection(
    accepted: Boolean,
    summaryExpanded: Boolean,
    spec: OnboardingLayoutSpec,
    onToggleAccepted: (Boolean) -> Unit,
    onToggleSummary: () -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minHeight = spec.policyCheckboxMinSizeDp.dp)
                .clickable(role = Role.Checkbox) { onToggleAccepted(!accepted) },
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Box(
                modifier = Modifier.defaultMinSize(
                    minWidth = spec.policyCheckboxMinSizeDp.dp,
                    minHeight = spec.policyCheckboxMinSizeDp.dp,
                ),
                contentAlignment = Alignment.Center,
            ) {
                Checkbox(checked = accepted, onCheckedChange = null)
            }
            Text(
                text = "Đồng ý chính sách & Điều khoản sử dụng (lưu ngoại tuyến)",
                modifier = Modifier.weight(1f),
                softWrap = true,
                maxLines = spec.maxLabelLines,
            )
        }

        OutlinedButton(
            onClick = onToggleSummary,
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(
                    minWidth = spec.minTouchTargetDp.dp,
                    minHeight = spec.secondaryActionMinHeightDp.dp,
                ),
        ) {
            Text(
                text = if (summaryExpanded) {
                    "Ẩn tóm tắt Điều khoản & Chính sách"
                } else {
                    "Xem tóm tắt Điều khoản & Chính sách (Ngoại tuyến)"
                },
                softWrap = true,
                maxLines = spec.maxLabelLines,
            )
        }

        if (summaryExpanded) {
            Card(modifier = Modifier.fillMaxWidth()) {
                Text(
                    text = OnboardingController.OFFLINE_POLICY_SUMMARY_VI,
                    modifier = Modifier.padding(14.dp),
                    style = MaterialTheme.typography.bodyMedium,
                    softWrap = true,
                    maxLines = spec.maxLabelLines,
                )
            }
        }
    }
}
