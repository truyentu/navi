package vn.navi

import android.os.Build
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.TripState
import vn.navi.features.billing.BillingScreen
import vn.navi.features.billing.BillingUiState
import vn.navi.features.dashboard.WatchDashboardController
import vn.navi.features.dashboard.WatchDashboardScreen
import vn.navi.features.diagnostics.OemDiagnosticsScreen
import vn.navi.features.diagnostics.OemDiagnosticsWizard
import vn.navi.features.journal.RideJournalController
import vn.navi.features.journal.RideJournalScreen
import vn.navi.features.journal.RideRecord
import vn.navi.features.location.NavForegroundService
import vn.navi.features.onboarding.OnboardingController
import vn.navi.features.onboarding.OnboardingScreen
import vn.navi.features.onboarding.WatchChoice
import vn.navi.features.routing.MapRoutingController
import vn.navi.features.routing.MapRoutingScreen
import vn.navi.features.search.ParsedNavIntent
import vn.navi.features.search.SearchController
import vn.navi.features.search.SearchScreen
import vn.navi.features.watch.WatchVendor

@Composable
fun NaviShellRoot(
    app: NaviApp,
    initialOffline: Boolean,
    incomingIntent: ParsedNavIntent,
    onConsumeIntent: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val onboarding = remember {
        OnboardingController(isOffline = initialOffline).apply {
            if (app.isPolicyAccepted()) {
                setPolicyAccepted(true)
                completeOfflineReady()
            }
        }
    }
    var onboardingState by remember { mutableStateOf(onboarding.state) }

    val routing = remember { MapRoutingController(app.coreGateway, app.apiClient, app.errorCatalog) }
    var routingState by remember { mutableStateOf(routing.state) }
    val gnssState by app.gnssBridge.stateFlow.collectAsStateWithLifecycle()

    val search = remember {
        SearchController(app.coreGateway, app.errorCatalog, searchFetcher = { q, leg ->
            app.apiClient.searchPlaces(query = q, includeLegacy63 = leg)
        })
    }
    var searchQuery by remember { mutableStateOf("") }
    var searchState by remember { mutableStateOf(search.state) }

    val dashboard = remember { WatchDashboardController(app.coreGateway, app.watchCoordinator) }
    var dashboardState by remember { mutableStateOf(dashboard.state) }
    val watchConnState by app.watchCoordinator.stateFlow.collectAsStateWithLifecycle()
    val journal = remember { RideJournalController(app.rideJournalRepository, preloadSync = false) }
    var journalState by remember { mutableStateOf(journal.state) }
    val diagnostics = remember {
        OemDiagnosticsWizard(OemDiagnosticsWizard.detectProfile(Build.MANUFACTURER, Build.BRAND), app.errorCatalog)
    }
    var diagnosticsState by remember { mutableStateOf(diagnostics.state) }
    var gmapsMirrorOn by remember { mutableStateOf(app.gmapsMirrorListener.isEnabled) }
    var billingState by remember { mutableStateOf(BillingUiState(flavorName = BuildConfig.DISTRIBUTION_FLAVOR)) }
    var activeTabName by rememberSaveable { mutableStateOf(ShellTab.MAP.name) }
    val activeTab = ShellTab.entries.firstOrNull { it.name == activeTabName } ?: ShellTab.MAP
    var routeJob by remember { mutableStateOf<Job?>(null) }
    var searchJob by remember { mutableStateOf<Job?>(null) }
    var tripStartedAtMs by remember { mutableStateOf(0L) }

    fun setTab(tab: ShellTab) { activeTabName = tab.name }

    fun launchRoute(origin: GeoPoint, dest: GeoPoint, via: List<GeoPoint> = emptyList(), label: String? = null) {
        routeJob?.cancel()
        routeJob = scope.launch { routingState = routing.planRoute(origin, dest, via, destinationLabel = label) }
    }

    fun launchSearch(query: String) {
        searchJob?.cancel()
        searchJob = scope.launch { searchState = search.search(query) }
    }

    fun startFgsIfPermitted() {
        if (NavForegroundService.canStartForeground(context)) {
            runCatching { ContextCompat.startForegroundService(context, NavForegroundService.startIntent(context)) }
        }
    }

    LaunchedEffect(Unit) { journalState = journal.loadAsync() }
    LaunchedEffect(watchConnState) {
        dashboardState = dashboard.syncFromConnection(watchConnState)
    }
    LaunchedEffect(app.watchCoordinator) {
        app.watchCoordinator.watchStopEvents.collect {
            val endedAt = System.currentTimeMillis()
            val liveGnss = app.gnssBridge.state
            if (routingState.tripSnapshot?.state == TripState.NAVIGATING) {
                val rec = buildCompletedRideRecord(routingState, liveGnss, tripStartedAtMs, endedAt)
                scope.launch { journalState = journal.recordRideAsync(rec) }
            }
            runCatching { context.stopService(NavForegroundService.stopIntent(context)) }
            app.gnssBridge.reset()
            routingState = routing.refreshTripSnapshot()
        }
    }

    LaunchedEffect(onboardingState.trialUnlockedOffline) {
        if (onboardingState.trialUnlockedOffline && !billingState.trialActive) {
            billingState = billingState.copy(trialActive = true, trialExpiresAt = billingState.trialExpiresAt ?: "7 ngày (ngoại tuyến)")
        }
    }

    LaunchedEffect(incomingIntent, onboardingState.completed) {
        if (!onboardingState.completed || incomingIntent == ParsedNavIntent.None) return@LaunchedEffect
        dispatchIncomingNavIntent(
            intent = incomingIntent,
            origin = routingState.origin,
            onTab = ::setTab,
            onRoute = { o, d, via, label -> launchRoute(o, d, via, label) },
            onSearch = { q -> searchQuery = q; launchSearch(q) },
            onInvalid = { routingState = routing.showError(it) },
        )
        onConsumeIntent()
    }

    LaunchedEffect(activeTab) {
        if (activeTab == ShellTab.BILLING) {
            val loaded = app.billingProvider.loadOfferings()
            billingState = loaded.copy(trialActive = billingState.trialActive, trialExpiresAt = billingState.trialExpiresAt)
        }
    }

    if (!onboardingState.completed) {
        OnboardingScreen(
            state = onboardingState,
            onTogglePolicyAccepted = { onboarding.setPolicyAccepted(it); app.savePolicyAccepted(it); onboardingState = onboarding.state },
            onTogglePolicySummary = { onboarding.togglePolicySummary(); onboardingState = onboarding.state },
            onSelectWatch = {
                onboarding.selectWatchMode(it); onboardingState = onboarding.state
                if (it == WatchChoice.XIAOMI_BAND) dashboardState = dashboard.selectWatchVendor(WatchVendor.XIAOMI)
                else if (it == WatchChoice.HUAWEI_FIT) dashboardState = dashboard.selectWatchVendor(WatchVendor.HUAWEI)
            },
            onAdvance = { onboarding.advance(); onboardingState = onboarding.state },
            onSkipToMap = { onboarding.skipToMap(); onboardingState = onboarding.state },
        )
        return
    }

    val effectiveRoutingState = mergeGnssWeakBanner(routingState, gnssState)

    Column(modifier = Modifier.fillMaxSize()) {
        ShellTabBar(activeTab = activeTab, onSelectTab = ::setTab)
        when (activeTab) {
            ShellTab.MAP -> MapRoutingScreen(
                state = effectiveRoutingState,
                onSelectMode = { routingState = routing.selectMode(it) },
                onToggleMainRoads = { routingState = routing.togglePreferMainRoads(it) },
                onPlanSampleRoute = { launchRoute(routingState.origin, GeoPoint(10.8712, 106.7689)) },
                onStartTrip = {
                    val next = routing.startNavigation(it)
                    routingState = next
                    if (next.tripSnapshot?.state == TripState.NAVIGATING) {
                        app.gnssBridge.reset(); app.watchCoordinator.syncTripState()
                        tripStartedAtMs = System.currentTimeMillis()
                        startFgsIfPermitted()
                    }
                },
                onStartFreeRide = {
                    app.gnssBridge.reset(); tripStartedAtMs = System.currentTimeMillis()
                    routingState = routing.startFreeRide(); app.watchCoordinator.syncTripState()
                    startFgsIfPermitted()
                },
                onStopTrip = {
                    val endedAt = System.currentTimeMillis()
                    val record = buildCompletedRideRecord(routingState, app.gnssBridge.state, tripStartedAtMs, endedAt)
                    runCatching { context.stopService(NavForegroundService.stopIntent(context)) }
                    app.gnssBridge.reset()
                    routingState = routing.stopNavigation(); app.watchCoordinator.syncTripState()
                    scope.launch { journalState = journal.recordRideAsync(record) }
                },
                onDismissError = { routingState = routing.dismissError() },
            )
            ShellTab.SEARCH -> SearchScreen(
                query = searchQuery,
                state = searchState,
                onQueryChange = { searchQuery = it },
                onExecuteSearch = { launchSearch(it) },
                onSelectPlace = { place ->
                    setTab(ShellTab.MAP)
                    launchRoute(routingState.origin, GeoPoint(place.lat, place.lon), label = place.name)
                },
            )
            ShellTab.WATCH -> WatchDashboardScreen(
                state = dashboardState,
                onSelectStyle = { dashboardState = dashboard.selectStyle(it) },
                onSelectSleepMode = { dashboardState = dashboard.selectSleepMode(it) },
                onAdjustClockPx = { dashboardState = dashboard.setClockPx(it) },
                onAdjustStreetPx = { dashboardState = dashboard.setStreetPx(it) },
                onSelectRouteColor = { dashboardState = dashboard.setRouteColorIndex(it) },
                onSelectRotation = { dashboardState = dashboard.setRotationDeg(it) },
                onSetHapticMaster = { dashboardState = dashboard.setHapticMaster(it) },
                onSelectHapticPreset = { dashboardState = dashboard.updateHapticPreset(it) },
                onToggleHapticChannels = { t, sc, os, c -> dashboardState = dashboard.setHapticChannels(t, sc, os, c) },
                onSetHapticStrength = { dashboardState = dashboard.setHapticStrength(it) },
                onAdjustCooldownS = { dashboardState = dashboard.updateHapticCooldown(it) },
                onManualPing = { dashboard.requestManualPing(isDashboardInForeground = true); dashboardState = dashboard.state },
                onYieldBle = { dashboardState = dashboard.requestYieldBleToCompanion() },
                onSelectVendor = { dashboardState = dashboard.selectWatchVendor(it) },
                onClearStuckSession = { dashboardState = dashboard.requestClearStuckSession() },
            )
            ShellTab.JOURNAL -> RideJournalScreen(
                state = journalState,
                onExportGpx = { journal.exportGpx(it); journalState = journal.state },
                onRecordSampleRide = {
                    val now = System.currentTimeMillis()
                    val rec = RideRecord("ride-$now", "Chuyến mẫu Thủ Đức", now - 600_000L, now, 6_400, 50f, 38f, 2, 4_500, listOf(GeoPoint(10.776912, 106.700934), GeoPoint(10.871245, 106.768912)))
                    scope.launch { journalState = journal.recordRideAsync(rec) }
                },
            )
            ShellTab.DIAGNOSTICS -> OemDiagnosticsScreen(
                state = diagnosticsState,
                gmapsMirrorEnabled = gmapsMirrorOn,
                onRefreshSystemPermissions = { perm ->
                    diagnosticsState = diagnostics.updateChecklist(
                        locationGranted = perm.locationGranted,
                        notificationAccessGranted = perm.notificationAccessGranted,
                        batteryUnrestricted = perm.batteryUnrestricted || diagnostics.state.batteryUnrestricted,
                    )
                },
                onToggleGmapsMirror = { gmapsMirrorOn = it; app.gmapsMirrorListener.setEnabled(it) },
                onToggleBatteryUnrestricted = { diagnosticsState = diagnostics.updateChecklist(batteryUnrestricted = it) },
                onToggleAssociatedLaunch = { diagnosticsState = diagnostics.updateChecklist(associatedLaunchAllowed = it) },
            )
            ShellTab.BILLING -> BillingScreen(
                state = billingState,
                onActivateTrial = {
                    scope.launch {
                        val res = try { app.apiClient.startNonIapTrial(app.deviceId, BuildConfig.API_PLATFORM_ID) }
                        catch (ce: CancellationException) { throw ce } catch (_: Exception) { null }
                        billingState = billingState.copy(trialActive = true, trialExpiresAt = res?.trialExpiresAt ?: "7 ngày (ngoại tuyến)")
                    }
                },
                onReloadOfferings = {
                    scope.launch {
                        val loaded = app.billingProvider.loadOfferings()
                        billingState = loaded.copy(trialActive = billingState.trialActive, trialExpiresAt = billingState.trialExpiresAt)
                    }
                },
                onSelectOffering = { },
            )
        }
    }
}
