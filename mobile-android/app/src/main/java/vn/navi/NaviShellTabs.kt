package vn.navi

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.TripState
import vn.navi.features.errors.LocalizedError
import vn.navi.features.journal.RideRecord
import vn.navi.features.location.GnssBridgeState
import vn.navi.features.onboarding.OnboardingLayoutSpec
import vn.navi.features.routing.MapRoutingUiState
import vn.navi.features.search.ParsedNavIntent

internal enum class ShellTab(val labelVi: String) {
    MAP("Bản đồ"),
    SEARCH("Tìm kiếm"),
    WATCH("Đồng hồ"),
    JOURNAL("Nhật ký"),
    DIAGNOSTICS("Chẩn đoán"),
    BILLING("Gói cước"),
}

@Composable
internal fun ShellTabBar(
    activeTab: ShellTab,
    onSelectTab: (ShellTab) -> Unit,
) {
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .horizontalScroll(rememberScrollState())
            .padding(8.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        ShellTab.entries.forEach { tab ->
            val mod = Modifier.defaultMinSize(minWidth = minDp, minHeight = minDp)
            if (activeTab == tab) {
                Button(onClick = { onSelectTab(tab) }, modifier = mod) { Text(tab.labelVi) }
            } else {
                OutlinedButton(onClick = { onSelectTab(tab) }, modifier = mod) { Text(tab.labelVi) }
            }
        }
    }
}

internal fun dispatchIncomingNavIntent(
    intent: ParsedNavIntent,
    origin: GeoPoint,
    onTab: (ShellTab) -> Unit,
    onRoute: (GeoPoint, GeoPoint, List<GeoPoint>, String?) -> Unit,
    onSearch: (String) -> Unit,
    onInvalid: (LocalizedError) -> Unit,
) {
    when (intent) {
        is ParsedNavIntent.Destination -> {
            onTab(ShellTab.MAP)
            onRoute(origin, intent.point, emptyList(), intent.label)
        }
        is ParsedNavIntent.RoutePoints -> {
            onTab(ShellTab.MAP)
            val pts = intent.points
            if (pts.size == 1) onRoute(origin, pts.first(), emptyList(), null)
            else onRoute(pts.first(), pts.last(), pts.subList(1, pts.lastIndex), null)
        }
        is ParsedNavIntent.SearchQuery -> {
            onTab(ShellTab.SEARCH)
            onSearch(intent.query)
        }
        is ParsedNavIntent.Invalid -> {
            onTab(ShellTab.MAP)
            onInvalid(intent.error)
        }
        ParsedNavIntent.None -> Unit
    }
}

internal fun mergeGnssWeakBanner(
    routingState: MapRoutingUiState,
    gnssState: GnssBridgeState,
): MapRoutingUiState = if (routingState.bannerError == null &&
    routingState.tripSnapshot?.state == TripState.NAVIGATING &&
    gnssState.weakSignalWarning != null
) {
    routingState.copy(bannerError = gnssState.weakSignalWarning)
} else {
    routingState
}

internal fun buildCompletedRideRecord(
    routingState: MapRoutingUiState,
    gnssState: GnssBridgeState,
    startedAtMs: Long,
    endedAtMs: Long,
): RideRecord {
    val startMs = if (startedAtMs > 0L && startedAtMs <= endedAtMs) startedAtMs else endedAtMs
    val elapsedHours = ((endedAtMs - startMs).coerceAtLeast(0L)) / 3_600_000.0
    val selectedRoute = routingState.candidates.firstOrNull { it.index == routingState.selectedRouteIndex }
        ?: routingState.candidates.firstOrNull()
    val distanceM = if (gnssState.samplesPushed > 0) {
        selectedRoute?.distanceM?.toInt() ?: 0
    } else {
        0
    }
    val maxKph = gnssState.maxSpeedKph.coerceAtLeast(0f)
    val avgKph = if (distanceM > 0 && elapsedHours > 0.0) {
        ((distanceM / 1000.0) / elapsedHours).toFloat().coerceAtMost(maxKph.coerceAtLeast(1f))
    } else {
        0f
    }
    val fuelVnd = ((distanceM / 1000.0) * 700.0).roundToInt()
    val trackPoints = buildList {
        add(routingState.origin)
        gnssState.lastSample?.let { add(GeoPoint(it.lat, it.lon)) }
        routingState.destination?.let { add(it) }
    }
    return RideRecord(
        id = "ride-$endedAtMs",
        title = routingState.destinationLabel ?: "Chuyến đi Navi",
        startedAtMs = startMs,
        endedAtMs = endedAtMs,
        distanceM = distanceM,
        maxSpeedKph = maxKph,
        avgSpeedKph = avgKph,
        speedCamsPassed = 0,
        estimatedFuelVnd = fuelVnd,
        trackPoints = trackPoints,
    )
}
