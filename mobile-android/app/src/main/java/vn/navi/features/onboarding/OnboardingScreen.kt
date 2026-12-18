package vn.navi.features.onboarding

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp

@Composable
fun OnboardingScreen(
    state: OnboardingUiState,
    onTogglePolicyAccepted: (Boolean) -> Unit,
    onTogglePolicySummary: () -> Unit,
    onSelectWatch: (WatchChoice) -> Unit,
    onAdvance: () -> Unit,
    onSkipToMap: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val spec = OnboardingLayoutSpec.forFontScale(LocalDensity.current.fontScale)
    val scrollState = rememberScrollState()

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scrollState)
            .padding(spec.contentPaddingDp.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (state.isOfflineBannerVisible) {
            Card(
                modifier = Modifier.fillMaxWidth(),
                colors = CardDefaults.cardColors(containerColor = Color(0xFF0F2537)),
            ) {
                Text(
                    text = "Đang ở chế độ ngoại tuyến (Máy bay). Bạn vẫn đồng ý chính sách, hoàn tất thiết lập và dùng thử ngay không cần mạng.",
                    modifier = Modifier.padding(14.dp),
                    color = Color.White,
                    softWrap = true,
                    maxLines = spec.maxLabelLines,
                )
            }
        }

        Text(
            text = stepTitle(state.step),
            style = MaterialTheme.typography.headlineSmall,
            softWrap = true,
            maxLines = spec.maxLabelLines,
        )
        Text(
            text = stepSubtitle(state.step),
            style = MaterialTheme.typography.bodyLarge,
            softWrap = true,
            maxLines = spec.maxLabelLines,
        )

        if (state.step == OnboardingStep.WELCOME) {
            OfflinePolicyConsentSection(
                accepted = state.policyAccepted,
                summaryExpanded = state.policySummaryExpanded,
                spec = spec,
                onToggleAccepted = onTogglePolicyAccepted,
                onToggleSummary = onTogglePolicySummary,
            )
        }

        if (state.step == OnboardingStep.WATCH_SELECTION) {
            WatchChoiceButton(
                label = "Xiaomi Smart Band 9 / 9 Pro",
                selected = state.selectedWatch == WatchChoice.XIAOMI_BAND,
                spec = spec,
                onClick = { onSelectWatch(WatchChoice.XIAOMI_BAND) },
            )
            WatchChoiceButton(
                label = "Huawei Watch Fit 5",
                selected = state.selectedWatch == WatchChoice.HUAWEI_FIT,
                spec = spec,
                onClick = { onSelectWatch(WatchChoice.HUAWEI_FIT) },
            )
            WatchChoiceButton(
                label = "Chưa ghép đồng hồ (dùng điện thoại trước)",
                selected = state.selectedWatch == WatchChoice.SKIP_FOR_NOW,
                spec = spec,
                onClick = { onSelectWatch(WatchChoice.SKIP_FOR_NOW) },
            )
        }

        Spacer(modifier = Modifier.height(8.dp))

        val primaryLabel = if (state.step == OnboardingStep.PERMISSIONS_PREVIEW) {
            "Vào bản đồ ngay"
        } else {
            "Tiếp tục"
        }
        val canProceed = state.policyAccepted

        if (spec.stackActionButtonsVertically) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                PrimaryAction(primaryLabel, canProceed, spec, onAdvance, Modifier.fillMaxWidth())
                SkipAction("Bỏ qua → Dùng ngay", canProceed, spec, onSkipToMap, Modifier.fillMaxWidth())
            }
        } else {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                SkipAction("Bỏ qua", canProceed, spec, onSkipToMap, Modifier.weight(1f))
                PrimaryAction(primaryLabel, canProceed, spec, onAdvance, Modifier.weight(1f))
            }
        }
    }
}

@Composable
private fun OfflinePolicyConsentSection(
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
                text = if (summaryExpanded) "Ẩn tóm tắt Điều khoản & Chính sách" else "Xem tóm tắt Điều khoản & Chính sách (Ngoại tuyến)",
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

@Composable
private fun WatchChoiceButton(
    label: String,
    selected: Boolean,
    spec: OnboardingLayoutSpec,
    onClick: () -> Unit,
) {
    val modifier = Modifier
        .fillMaxWidth()
        .defaultMinSize(minWidth = spec.minTouchTargetDp.dp, minHeight = spec.secondaryActionMinHeightDp.dp)
    if (selected) {
        Button(onClick = onClick, modifier = modifier) {
            Text(text = label, softWrap = true, maxLines = spec.maxLabelLines)
        }
    } else {
        OutlinedButton(onClick = onClick, modifier = modifier) {
            Text(text = label, softWrap = true, maxLines = spec.maxLabelLines)
        }
    }
}

@Composable
private fun PrimaryAction(
    label: String,
    enabled: Boolean,
    spec: OnboardingLayoutSpec,
    onClick: () -> Unit,
    modifier: Modifier,
) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.defaultMinSize(
            minWidth = spec.minTouchTargetDp.dp,
            minHeight = spec.primaryActionMinHeightDp.dp,
        ),
    ) {
        Text(text = label, softWrap = true, maxLines = spec.maxLabelLines)
    }
}

@Composable
private fun SkipAction(
    label: String,
    enabled: Boolean,
    spec: OnboardingLayoutSpec,
    onClick: () -> Unit,
    modifier: Modifier,
) {
    OutlinedButton(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.defaultMinSize(
            minWidth = spec.minTouchTargetDp.dp,
            minHeight = spec.skipActionMinHeightDp.dp,
        ),
    ) {
        Text(text = label, softWrap = true, maxLines = spec.maxLabelLines)
    }
}

private fun stepTitle(step: OnboardingStep): String = when (step) {
    OnboardingStep.WELCOME -> "Chào mừng đến với Navi"
    OnboardingStep.WATCH_SELECTION -> "Chọn đồng hồ dẫn đường"
    OnboardingStep.PERMISSIONS_PREVIEW -> "Quyền định vị & thông báo"
    OnboardingStep.COMPLETED -> "Sẵn sàng dẫn đường"
}

private fun stepSubtitle(step: OnboardingStep): String = when (step) {
    OnboardingStep.WELCOME -> "Dẫn đường xe máy Việt Nam & đồng bộ đồng hồ mượt mà. Dùng thử 7 ngày không cần mạng, không cần thẻ."
    OnboardingStep.WATCH_SELECTION -> "Bạn có thể chọn mẫu đồng hồ ngay hoặc bỏ qua để vào bản đồ trước."
    OnboardingStep.PERMISSIONS_PREVIEW -> "Ứng dụng chỉ xin quyền vị trí khi bạn bấm bắt đầu dẫn đường. Bạn có thể bỏ qua bước này."
    OnboardingStep.COMPLETED -> "Chúc bạn di chuyển an toàn."
}
