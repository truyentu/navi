package vn.navi

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Button
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import vn.navi.core.mock.GeoPoint
import vn.navi.features.billing.BillingScreen
import vn.navi.features.billing.BillingUiState
import vn.navi.features.onboarding.OnboardingController
import vn.navi.features.onboarding.OnboardingLayoutSpec
import vn.navi.features.onboarding.OnboardingScreen
import vn.navi.features.routing.MapRoutingController
import vn.navi.features.routing.MapRoutingScreen
import vn.navi.features.search.ParsedNavIntent
import vn.navi.features.search.SearchController
import vn.navi.features.search.SearchScreen

private enum class ShellTab { MAP, SEARCH, BILLING }

@Composable
fun NaviShellRoot(
    app: NaviApp,
    initialOffline: Boolean,
    incomingIntent: ParsedNavIntent,
    onConsumeIntent: () -> Unit,
) {
    val scope = rememberCoroutineScope()
    val onboarding = remember { OnboardingController(isOffline = initialOffline) }
    var onboardingState by remember { mutableStateOf(onboarding.state) }

    val routing = remember { MapRoutingController(app.coreGateway, app.apiClient, app.errorCatalog) }
    var routingState by remember { mutableStateOf(routing.state) }

    val search = remember {
        SearchController(
            core = app.coreGateway,
            catalog = app.errorCatalog,
            searchFetcher = { q, legacy ->
                app.apiClient.searchPlaces(query = q, includeLegacy63 = legacy)
            },
        )
    }
    var searchQuery by remember { mutableStateOf("") }
    var searchState by remember { mutableStateOf(search.state) }

    var billingState by remember {
        mutableStateOf(BillingUiState(flavorName = BuildConfig.DISTRIBUTION_FLAVOR))
    }
    var activeTab by remember { mutableStateOf(ShellTab.MAP) }
    var routeJob by remember { mutableStateOf<Job?>(null) }
    var searchJob by remember { mutableStateOf<Job?>(null) }

    fun launchRoute(
        origin: GeoPoint,
        destination: GeoPoint,
        viaPoints: List<GeoPoint> = emptyList(),
        label: String? = null,
    ) {
        routeJob?.cancel()
        routeJob = scope.launch {
            routingState = routing.planRoute(
                origin = origin,
                destination = destination,
                viaPoints = viaPoints,
                destinationLabel = label,
            )
        }
    }

    fun launchSearch(query: String) {
        searchJob?.cancel()
        searchJob = scope.launch {
            searchState = search.search(query)
        }
    }

    LaunchedEffect(onboardingState.trialUnlockedOffline) {
        if (onboardingState.trialUnlockedOffline && !billingState.trialActive) {
            billingState = billingState.copy(
                trialActive = true,
                trialExpiresAt = billingState.trialExpiresAt ?: "7 ngày (ngoại tuyến)",
            )
        }
    }

    LaunchedEffect(incomingIntent, onboardingState.completed) {
        if (!onboardingState.completed || incomingIntent == ParsedNavIntent.None) return@LaunchedEffect
        when (incomingIntent) {
            is ParsedNavIntent.Destination -> {
                activeTab = ShellTab.MAP
                launchRoute(routingState.origin, incomingIntent.point, label = incomingIntent.label)
                onConsumeIntent()
            }
            is ParsedNavIntent.RoutePoints -> {
                activeTab = ShellTab.MAP
                val pts = incomingIntent.points
                if (pts.size == 1) {
                    launchRoute(routingState.origin, pts.first())
                } else {
                    launchRoute(pts.first(), pts.last(), viaPoints = pts.subList(1, pts.lastIndex))
                }
                onConsumeIntent()
            }
            is ParsedNavIntent.SearchQuery -> {
                activeTab = ShellTab.SEARCH
                searchQuery = incomingIntent.query
                launchSearch(incomingIntent.query)
                onConsumeIntent()
            }
            is ParsedNavIntent.Invalid -> {
                activeTab = ShellTab.MAP
                routingState = routing.showError(incomingIntent.error)
                onConsumeIntent()
            }
            ParsedNavIntent.None -> Unit
        }
    }

    LaunchedEffect(activeTab) {
        if (activeTab == ShellTab.BILLING) {
            val loaded = app.billingProvider.loadOfferings()
            billingState = loaded.copy(
                trialActive = billingState.trialActive,
                trialExpiresAt = billingState.trialExpiresAt,
            )
        }
    }

    if (!onboardingState.completed) {
        OnboardingScreen(
            state = onboardingState,
            onTogglePolicyAccepted = { onboarding.setPolicyAccepted(it); onboardingState = onboarding.state },
            onTogglePolicySummary = { onboarding.togglePolicySummary(); onboardingState = onboarding.state },
            onSelectWatch = { onboarding.selectWatchMode(it); onboardingState = onboarding.state },
            onAdvance = { onboarding.advance(); onboardingState = onboarding.state },
            onSkipToMap = { onboarding.skipToMap(); onboardingState = onboarding.state },
        )
        return
    }

    Column(modifier = Modifier.fillMaxSize()) {
        val minDp = OnboardingLayoutSpec.MIN_TOUCH_TARGET_DP.dp
        Row(
            modifier = Modifier.fillMaxWidth().padding(8.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            listOf(ShellTab.MAP to "Bản đồ", ShellTab.SEARCH to "Tìm kiếm", ShellTab.BILLING to "Gói cước")
                .forEach { (tab, label) ->
                    val mod = Modifier.weight(1f).defaultMinSize(minWidth = minDp, minHeight = minDp)
                    if (activeTab == tab) {
                        Button(onClick = { activeTab = tab }, modifier = mod) { Text(label, softWrap = true) }
                    } else {
                        OutlinedButton(onClick = { activeTab = tab }, modifier = mod) { Text(label, softWrap = true) }
                    }
                }
        }
        when (activeTab) {
            ShellTab.MAP -> MapRoutingScreen(
                state = routingState,
                onSelectMode = { routingState = routing.selectMode(it) },
                onToggleMainRoads = { routingState = routing.togglePreferMainRoads(it) },
                onPlanSampleRoute = { launchRoute(routingState.origin, GeoPoint(10.8712, 106.7689)) },
                onStartTrip = { routingState = routing.startNavigation(it) },
                onStartFreeRide = { routingState = routing.startFreeRide() },
                onStopTrip = { routingState = routing.stopNavigation() },
                onDismissError = { routingState = routing.dismissError() },
            )
            ShellTab.SEARCH -> SearchScreen(
                query = searchQuery,
                state = searchState,
                onQueryChange = { searchQuery = it },
                onExecuteSearch = { launchSearch(it) },
                onSelectPlace = { place ->
                    activeTab = ShellTab.MAP
                    launchRoute(routingState.origin, GeoPoint(place.lat, place.lon), label = place.name)
                },
            )
            ShellTab.BILLING -> BillingScreen(
                state = billingState,
                onActivateTrial = {
                    scope.launch {
                        val res = try {
                            app.apiClient.startNonIapTrial(app.deviceId, BuildConfig.API_PLATFORM_ID)
                        } catch (ce: CancellationException) {
                            throw ce
                        } catch (_: Exception) {
                            null
                        }
                        billingState = billingState.copy(
                            trialActive = true,
                            trialExpiresAt = res?.trialExpiresAt ?: "7 ngày (ngoại tuyến)",
                        )
                    }
                },
                onReloadOfferings = {
                    scope.launch {
                        val loaded = app.billingProvider.loadOfferings()
                        billingState = loaded.copy(
                            trialActive = billingState.trialActive,
                            trialExpiresAt = billingState.trialExpiresAt,
                        )
                    }
                },
                onSelectOffering = { },
            )
        }
    }
}
