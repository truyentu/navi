package vn.navi.features.errors

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun ErrorBanner(
    error: LocalizedError,
    onAction: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val containerColor = when (error.severity) {
        "critical", "error" -> Color(0xFF3B1219)
        "warning" -> Color(0xFF33260D)
        else -> Color(0xFF0F2537)
    }
    Card(
        modifier = modifier.fillMaxWidth(),
        colors = CardDefaults.cardColors(containerColor = containerColor),
    ) {
        Column(
            modifier = Modifier.padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = error.titleVi,
                style = MaterialTheme.typography.titleMedium,
                color = Color.White,
                softWrap = true,
            )
            Text(
                text = error.messageVi,
                style = MaterialTheme.typography.bodyMedium,
                color = Color(0xFFE2E8F0),
                softWrap = true,
            )
            Text(
                text = error.actionVi,
                style = MaterialTheme.typography.bodySmall,
                color = Color(0xFFCBD5E1),
                softWrap = true,
            )
            Button(
                onClick = onAction,
                modifier = Modifier
                    .fillMaxWidth()
                    .defaultMinSize(
                        minWidth = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp,
                        minHeight = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp,
                    ),
            ) {
                Text(text = error.ctaVi, softWrap = true)
            }
        }
    }
}
