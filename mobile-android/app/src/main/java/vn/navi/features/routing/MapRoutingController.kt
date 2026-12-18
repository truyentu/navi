package vn.navi.features.routing

import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.GeoPoint
import vn.navi.core.mock.NaviError
import vn.navi.core.mock.RouteCandidate
import vn.navi.core.mock.RouteRequest
import vn.navi.core.mock.TravelMode
import vn.navi.core.mock.TripSnapshot
import vn.navi.data.ApiException
import vn.navi.data.NaviApiClient
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

data class MapRoutingUiState(
    val origin: GeoPoint = GeoPoint(10.7769, 106.7009),
    val destination: GeoPoint? = null,
    val viaPoints: List<GeoPoint> = emptyList(),
    val destinationLabel: String? = null,
    val mode: TravelMode = TravelMode.MOTORCYCLE,
    val preferMainRoads: Boolean = false,
    val candidates: List<RouteCandidate> = emptyList(),
    val selectedRouteIndex: UInt = 0u,
    val usedOfflineFallback: Boolean = false,
    val tripSnapshot: TripSnapshot? = null,
    val bannerError: LocalizedError? = null,
)

class MapRoutingController(
    private val core: NaviCoreGateway,
    private val api: NaviApiClient,
    private val catalog: ErrorCatalog,
    private val workDispatcher: CoroutineDispatcher = Dispatchers.Default,
    private val epochSecProvider: () -> Long = { System.currentTimeMillis() / 1_000L },
) {
    @Volatile
    var state: MapRoutingUiState = MapRoutingUiState(tripSnapshot = core.getTripSnapshot())
        private set

    fun selectMode(mode: TravelMode): MapRoutingUiState {
        state = state.copy(mode = mode)
        return state
    }

    fun togglePreferMainRoads(enabled: Boolean): MapRoutingUiState {
        state = state.copy(preferMainRoads = enabled)
        return state
    }

    fun dismissError(): MapRoutingUiState {
        state = state.copy(bannerError = null)
        return state
    }

    fun showError(error: LocalizedError): MapRoutingUiState {
        state = state.copy(bannerError = error)
        return state
    }

    suspend fun planRoute(
        origin: GeoPoint,
        destination: GeoPoint,
        viaPoints: List<GeoPoint> = emptyList(),
        mode: TravelMode = state.mode,
        preferMainRoads: Boolean = state.preferMainRoads,
        destinationLabel: String? = state.destinationLabel,
    ): MapRoutingUiState {
        return try {
            val online = api.computeRoute(
                origin = origin,
                destination = destination,
                mode = mode,
                viaPoints = viaPoints,
                preferMainRoads = preferMainRoads,
            )
            if (online.isEmpty()) {
                state = state.copy(
                    origin = origin,
                    destination = destination,
                    viaPoints = viaPoints,
                    destinationLabel = destinationLabel,
                    mode = mode,
                    preferMainRoads = preferMainRoads,
                    candidates = emptyList(),
                    usedOfflineFallback = false,
                    bannerError = catalog.resolveOrFallback("ROUTE_NO_PATH"),
                )
                return state
            }
            val epoch = epochSecProvider()
            val enriched = withContext(workDispatcher) {
                online.map { candidate ->
                    candidate.copy(regulations = core.checkRouteRegulations(candidate.polyline6, epoch))
                }
            }
            state = state.copy(
                origin = origin,
                destination = destination,
                viaPoints = viaPoints,
                destinationLabel = destinationLabel,
                mode = mode,
                preferMainRoads = preferMainRoads,
                candidates = enriched,
                selectedRouteIndex = 0u,
                usedOfflineFallback = false,
                bannerError = null,
            )
            state
        } catch (ce: CancellationException) {
            throw ce
        } catch (ex: ApiException) {
            if (!ex.fallbackOffline) {
                state = state.copy(
                    origin = origin,
                    destination = destination,
                    viaPoints = viaPoints,
                    destinationLabel = destinationLabel,
                    mode = mode,
                    preferMainRoads = preferMainRoads,
                    candidates = emptyList(),
                    usedOfflineFallback = false,
                    bannerError = catalog.resolveOrFallback(ex.errorCode),
                )
                state
            } else {
                fallbackOffline(origin, destination, viaPoints, mode, preferMainRoads, destinationLabel)
            }
        } catch (_: IOException) {
            fallbackOffline(origin, destination, viaPoints, mode, preferMainRoads, destinationLabel)
        } catch (err: NaviError) {
            state = state.copy(
                origin = origin,
                destination = destination,
                viaPoints = viaPoints,
                destinationLabel = destinationLabel,
                mode = mode,
                preferMainRoads = preferMainRoads,
                candidates = emptyList(),
                usedOfflineFallback = false,
                bannerError = catalog.fromNaviError(err),
            )
            state
        } catch (_: Exception) {
            fallbackOffline(origin, destination, viaPoints, mode, preferMainRoads, destinationLabel)
        }
    }

    private suspend fun fallbackOffline(
        origin: GeoPoint,
        destination: GeoPoint,
        viaPoints: List<GeoPoint>,
        mode: TravelMode,
        preferMainRoads: Boolean,
        destinationLabel: String?,
    ): MapRoutingUiState = try {
        val result = withContext(workDispatcher) {
            core.planRoute(
                RouteRequest(
                    origin = origin,
                    destination = destination,
                    viaPoints = viaPoints,
                    mode = mode,
                    preferMainRoads = preferMainRoads,
                    headingDeg = null,
                    allowOfflineFallback = true,
                ),
            )
        }
        state = state.copy(
            origin = origin,
            destination = destination,
            viaPoints = viaPoints,
            destinationLabel = destinationLabel,
            mode = mode,
            preferMainRoads = preferMainRoads,
            candidates = result.candidates,
            selectedRouteIndex = 0u,
            usedOfflineFallback = true,
            bannerError = catalog.resolveOrFallback("ROUTE_OFFLINE_FALLBACK"),
        )
        state
    } catch (ce: CancellationException) {
        throw ce
    } catch (ex: Exception) {
        state = state.copy(
            origin = origin,
            destination = destination,
            viaPoints = viaPoints,
            destinationLabel = destinationLabel,
            mode = mode,
            preferMainRoads = preferMainRoads,
            candidates = emptyList(),
            usedOfflineFallback = false,
            bannerError = catalog.fromThrowable(ex),
        )
        state
    }

    fun startNavigation(routeIndex: UInt = state.selectedRouteIndex): MapRoutingUiState = try {
        core.startTrip(routeIndex)
        state = state.copy(
            selectedRouteIndex = routeIndex,
            tripSnapshot = core.getTripSnapshot(),
            bannerError = null,
        )
        state
    } catch (ex: Exception) {
        state = state.copy(bannerError = catalog.fromThrowable(ex))
        state
    }

    fun startFreeRide(): MapRoutingUiState {
        core.startFreeRide()
        state = state.copy(tripSnapshot = core.getTripSnapshot(), bannerError = null)
        return state
    }

    fun stopNavigation(): MapRoutingUiState {
        core.stopTrip()
        state = state.copy(tripSnapshot = core.getTripSnapshot())
        return state
    }

    fun refreshTripSnapshot(): MapRoutingUiState {
        state = state.copy(tripSnapshot = core.getTripSnapshot())
        return state
    }
}
