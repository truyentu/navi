package vn.navi.features.search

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
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import vn.navi.data.PlaceItem
import vn.navi.features.errors.ErrorBanner
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun SearchScreen(
    query: String,
    state: SearchUiState,
    onQueryChange: (String) -> Unit,
    onExecuteSearch: (String) -> Unit,
    onSelectPlace: (PlaceItem) -> Unit,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp

    LaunchedEffect(query) {
        if (query.isBlank()) {
            onExecuteSearch("")
        } else {
            delay(SearchController.DEBOUNCE_MS)
            onExecuteSearch(query)
        }
    }

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        OutlinedTextField(
            value = query,
            onValueChange = onQueryChange,
            label = { Text("Tìm địa chỉ Việt Nam (hỗ trợ đ/d, hẻm xuyệt)") },
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
        )

        Button(
            onClick = { onExecuteSearch(query) },
            modifier = Modifier
                .fillMaxWidth()
                .defaultMinSize(minWidth = minDp, minHeight = minDp),
        ) {
            Text("Tìm địa điểm")
        }

        state.error?.let { err ->
            ErrorBanner(error = err, onAction = { onExecuteSearch(query) })
        }

        state.items.forEach { place ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(
                    modifier = Modifier.padding(12.dp),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Text(text = place.name, style = MaterialTheme.typography.titleMedium, softWrap = true)
                    val legacy = place.legacyProvince63?.takeIf { it != place.province34 }
                    val subtitle = if (legacy != null) "${place.province34} (cũ: $legacy)" else place.province34
                    Text(text = subtitle, style = MaterialTheme.typography.bodySmall, softWrap = true)
                    Button(
                        onClick = { onSelectPlace(place) },
                        modifier = Modifier
                            .fillMaxWidth()
                            .defaultMinSize(minWidth = minDp, minHeight = minDp),
                    ) {
                        Text("Dẫn đường tới đây")
                    }
                }
            }
        }
    }
}
