import Combine
import Foundation
import NaviCoreStub

public extension TravelMode {
    var apiModeString: String {
        switch self {
        case .motorcycle: return "motorcycle"
        case .car: return "car"
        case .walk: return "walk"
        }
    }

    var labelVi: String {
        switch self {
        case .motorcycle: return "Xe máy"
        case .car: return "Ô tô"
        case .walk: return "Đi bộ"
        }
    }
}

@MainActor
public final class MapRoutingViewModel: ObservableObject {
    @Published public var travelMode: TravelMode = .motorcycle
    @Published public var preferMainRoads: Bool = false
    @Published public private(set) var candidates: [RouteCandidate] = []
    @Published public private(set) var selectedIndex: UInt32 = 0
    @Published public private(set) var servedOffline: Bool = false
    @Published public private(set) var activeTripId: UInt16?
    @Published public private(set) var bannerError: LocalizedNaviError?
    @Published public private(set) var isLoading: Bool = false

    public let mapConfig: MapLibreViewportConfig
    private let coreSession: NaviCoreSessionProtocol
    private let apiClient: NaviApiClientProtocol
    private let locationService: BackgroundLocationService?
    private let catalog: NaviErrorCatalog
    private let nowEpochSec: () -> Int64
    private var routeRequestSeq: UInt64 = 0
    private var lastRouteArgs: (origin: GeoPoint, destination: GeoPoint, viaPoints: [GeoPoint])?

    public var selectedCandidate: RouteCandidate? {
        candidates.first(where: { $0.index == selectedIndex }) ?? candidates.first
    }

    public init(
        coreSession: NaviCoreSessionProtocol,
        apiClient: NaviApiClientProtocol,
        locationService: BackgroundLocationService? = nil,
        catalog: NaviErrorCatalog = .shared,
        mapConfig: MapLibreViewportConfig = MapLibreViewportConfig(),
        nowEpochSec: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970) }
    ) {
        self.coreSession = coreSession
        self.apiClient = apiClient
        self.locationService = locationService
        self.catalog = catalog
        self.mapConfig = mapConfig
        self.nowEpochSec = nowEpochSec
    }

    public func selectCandidate(index: UInt32) {
        guard candidates.contains(where: { $0.index == index }) else { return }
        selectedIndex = index
    }

    public func dismissBannerError() {
        bannerError = nil
    }

    public func retryLastRoute(fallbackOrigin: GeoPoint, fallbackDestination: GeoPoint) async {
        let target = lastRouteArgs ?? (fallbackOrigin, fallbackDestination, [])
        await planRoute(origin: target.origin, destination: target.destination, viaPoints: target.viaPoints)
    }

    public func planRoute(
        origin: GeoPoint,
        destination: GeoPoint,
        viaPoints: [GeoPoint] = [],
        allowOfflineFallback: Bool = true,
        scenario: String? = nil
    ) async {
        routeRequestSeq &+= 1
        let currentSeq = routeRequestSeq
        lastRouteArgs = (origin, destination, viaPoints)
        isLoading = true
        defer {
            if routeRequestSeq == currentSeq { isLoading = false }
        }

        let apiReq = RouteApiRequest(
            origin: ApiGeoPoint(lat: origin.lat, lon: origin.lon),
            destination: ApiGeoPoint(lat: destination.lat, lon: destination.lon),
            viaPoints: viaPoints.map { ApiGeoPoint(lat: $0.lat, lon: $0.lon) },
            mode: travelMode.apiModeString,
            alternates: 2,
            preferMainRoads: preferMainRoads
        )

        do {
            let response = try await apiClient.computeRoute(apiReq, scenario: scenario)
            guard !Task.isCancelled, routeRequestSeq == currentSeq else { return }
            let epoch = nowEpochSec()
            let mapped = response.routes.enumerated().map { idx, item -> RouteCandidate in
                let steps = item.steps.map {
                    RouteStep(
                        maneuverId: $0.maneuverId,
                        roundaboutExit: $0.roundaboutExit,
                        distanceM: $0.distanceM,
                        streetName: $0.streetName,
                        location: GeoPoint(lat: $0.location.lat, lon: $0.location.lon)
                    )
                }
                let regs = coreSession.checkRouteRegulations(polyline6: item.polyline6, epochSec: epoch)
                return RouteCandidate(
                    index: UInt32(idx),
                    distanceM: item.distanceM,
                    durationS: item.durationS,
                    polyline6: item.polyline6,
                    steps: steps,
                    hasLastMileWalk: item.hasLastMileWalk,
                    lastMileWalkM: item.lastMileWalkM,
                    usedOfflineEngine: false,
                    regulations: regs
                )
            }
            candidates = mapped
            selectedIndex = mapped.first?.index ?? 0
            servedOffline = false
            bannerError = mapped.isEmpty ? catalog.resolve(.routeNoPath) : nil
        } catch is CancellationError {
            return
        } catch let apiErr as NaviApiError {
            guard !Task.isCancelled, routeRequestSeq == currentSeq else { return }
            if apiErr.shouldFallbackOffline && allowOfflineFallback {
                fallbackToOfflineCore(origin: origin, destination: destination, viaPoints: viaPoints)
            } else {
                candidates = []
                servedOffline = false
                bannerError = apiErr.localized
            }
        } catch {
            guard !Task.isCancelled, routeRequestSeq == currentSeq else { return }
            if allowOfflineFallback {
                fallbackToOfflineCore(origin: origin, destination: destination, viaPoints: viaPoints)
            } else {
                candidates = []
                servedOffline = false
                bannerError = catalog.resolve(error: error)
            }
        }
    }

    @discardableResult
    public func startSelectedTrip() -> UInt16? {
        do {
            let tid = try coreSession.startTrip(routeIndex: selectedIndex)
            activeTripId = tid
            bannerError = nil
            let title = selectedCandidate?.steps.first?.streetName ?? "Hành trình Navi"
            locationService?.startTracking(tripId: tid, routeTitle: title)
            return tid
        } catch {
            bannerError = catalog.resolve(error: error)
            return nil
        }
    }

    public func stopActiveTrip() {
        locationService?.stopTracking()
        coreSession.stopTrip()
        activeTripId = nil
    }

    private func fallbackToOfflineCore(origin: GeoPoint, destination: GeoPoint, viaPoints: [GeoPoint]) {
        let req = RouteRequest(
            origin: origin,
            destination: destination,
            viaPoints: viaPoints,
            mode: travelMode,
            preferMainRoads: preferMainRoads,
            headingDeg: nil,
            allowOfflineFallback: true
        )
        do {
            let offline = try coreSession.planRoute(req: req)
            candidates = offline.candidates
            selectedIndex = offline.candidates.first?.index ?? 0
            servedOffline = true
            bannerError = catalog.resolve(.routeOfflineFallback)
        } catch {
            candidates = []
            servedOffline = false
            bannerError = catalog.resolve(error: error)
        }
    }
}
