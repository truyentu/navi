package vn.navi.features.routing

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.TravelMode
import vn.navi.core.mock.TripState
import vn.navi.features.errors.ErrorBanner
import vn.navi.features.onboarding.OnboardingLayoutSpec

@Composable
fun MapRoutingScreen(
    state: MapRoutingUiState,
    onSelectMode: (TravelMode) -> Unit,
    onToggleMainRoads: (Boolean) -> Unit,
    onPlanSampleRoute: () -> Unit,
    onStartTrip: (UInt) -> Unit,
    onStartFreeRide: () -> Unit,
    onStopTrip: () -> Unit,
    onDismissError: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val scroll = rememberScrollState()
    val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp

    Column(
        modifier = modifier
            .fillMaxSize()
            .verticalScroll(scroll)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        MapLibreHost(
            center = state.destination ?: state.origin,
            modifier = Modifier
                .fillMaxWidth()
                .height(220.dp),
        )

        state.bannerError?.let { err ->
            ErrorBanner(error = err, onAction = onDismissError)
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            listOf(
                TravelMode.MOTORCYCLE to "Xe máy",
                TravelMode.CAR to "Ô tô",
                TravelMode.WALK to "Đi bộ",
            ).forEach { (mode, label) ->
                val mod = Modifier
                    .weight(1f)
                    .defaultMinSize(minWidth = minDp, minHeight = minDp)
                if (state.mode == mode) {
                    Button(onClick = { onSelectMode(mode) }, modifier = mod) { Text(label, softWrap = true) }
                } else {
                    OutlinedButton(onClick = { onSelectMode(mode) }, modifier = mod) { Text(label, softWrap = true) }
                }
            }
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(
                text = "Ưu tiên đường lớn (tránh hẻm hẹp)",
                modifier = Modifier.weight(1f),
                softWrap = true,
            )
            Switch(checked = state.preferMainRoads, onCheckedChange = onToggleMainRoads)
        }

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Button(
                onClick = onPlanSampleRoute,
                modifier = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp),
            ) {
                Text("Tìm đường", softWrap = true)
            }
            OutlinedButton(
                onClick = onStartFreeRide,
                modifier = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp),
            ) {
                Text("Chạy tự do", softWrap = true)
            }
        }

        state.tripSnapshot?.takeIf { it.state == TripState.NAVIGATING }?.let { snap ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = "Đang dẫn đường • #${snap.tripId} • ${snap.streetName}",
                        style = MaterialTheme.typography.titleMedium,
                        softWrap = true,
                    )
                    Text("Giới hạn: ${snap.speedLimitKph} km/h • Còn ${snap.etaMin} phút", softWrap = true)
                    Button(
                        onClick = onStopTrip,
                        modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
                    ) {
                        Text("Kết thúc chuyến đi", softWrap = true)
                    }
                }
            }
        }

        state.candidates.forEach { candidate ->
            Card(modifier = Modifier.fillMaxWidth()) {
                Column(modifier = Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val km = candidate.distanceM.toDouble() / 1000.0
                    val mins = (candidate.durationS.toInt() + 59) / 60
                    Text(
                        text = "Tuyến #${candidate.index + 1u}: ${"%.1f".format(km)} km • $mins phút",
                        style = MaterialTheme.typography.titleMedium,
                        softWrap = true,
                    )
                    if (candidate.hasLastMileWalk) {
                        Text("Có đoạn đi bộ cuối: ${candidate.lastMileWalkM} m", softWrap = true)
                    }
                    candidate.regulations.forEach { reg ->
                        Text("Lưu ý tuyến đường: ${reg.summaryVi}", softWrap = true)
                    }
                    Button(
                        onClick = { onStartTrip(candidate.index) },
                        modifier = Modifier.fillMaxWidth().defaultMinSize(minWidth = minDp, minHeight = minDp),
                    ) {
                        Text("Bắt đầu tuyến #${candidate.index + 1u}", softWrap = true)
                    }
                }
            }
        }
    }
}

@Composable
private fun MapLibreHost(center: GeoPoint, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val lifecycleOwner = LocalLifecycleOwner.current
    val mapView = remember {
        MapView(context).apply {
            onCreate(null)
            getMapAsync { map ->
                map.setStyle(Style.Builder().fromJson(OFFLINE_SAFE_STYLE_JSON))
            }
        }
    }

    LaunchedEffect(center, mapView) {
        mapView.getMapAsync { map ->
            map.moveCamera(
                CameraUpdateFactory.newCameraPosition(
                    CameraPosition.Builder()
                        .target(LatLng(center.lat, center.lon))
                        .zoom(14.0)
                        .build(),
                ),
            )
        }
    }

    DisposableEffect(lifecycleOwner, mapView) {
        var isStarted = false
        var isResumed = false
        var isDestroyed = false

        val observer = LifecycleEventObserver { _, event ->
            if (isDestroyed) return@LifecycleEventObserver
            when (event) {
                Lifecycle.Event.ON_START -> if (!isStarted) { mapView.onStart(); isStarted = true }
                Lifecycle.Event.ON_RESUME -> if (!isResumed) { mapView.onResume(); isResumed = true }
                Lifecycle.Event.ON_PAUSE -> if (isResumed) { mapView.onPause(); isResumed = false }
                Lifecycle.Event.ON_STOP -> if (isStarted) { mapView.onStop(); isStarted = false }
                Lifecycle.Event.ON_DESTROY -> {
                    if (isResumed) { mapView.onPause(); isResumed = false }
                    if (isStarted) { mapView.onStop(); isStarted = false }
                    mapView.onDestroy()
                    isDestroyed = true
                }
                else -> Unit
            }
        }
        lifecycleOwner.lifecycle.addObserver(observer)
        onDispose {
            lifecycleOwner.lifecycle.removeObserver(observer)
            if (!isDestroyed) {
                if (isResumed) { mapView.onPause(); isResumed = false }
                if (isStarted) { mapView.onStop(); isStarted = false }
                mapView.onDestroy()
                isDestroyed = true
            }
        }
    }

    AndroidView(factory = { mapView }, modifier = modifier)
}

private const val OFFLINE_SAFE_STYLE_JSON =
    """{"version":8,"name":"navi-offline-base","sources":{},"layers":[{"id":"bg","type":"background","paint":{"background-color":"#0A111D"}}]}"""
