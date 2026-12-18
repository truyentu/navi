import SwiftUI
import NaviCoreStub

public protocol NaviCoreSessionProtocol {
    func planRoute(req: RouteRequest) throws -> RoutePlanResult
    func startTrip(routeIndex: UInt32) throws -> UInt16
    func stopTrip()
    func getTripSnapshot() -> TripSnapshot
    func checkRouteRegulations(polyline6: String, epochSec: Int64) -> [RegulationNotice]
}

extension NaviCoreSession: NaviCoreSessionProtocol {}

public enum NaviTab: Hashable {
    case map
    case search
    case share
}

public struct NaviRootView: View {
    @StateObject private var onboardingVM: OnboardingViewModel
    @StateObject private var mapRoutingVM: MapRoutingViewModel
    @StateObject private var searchVM: SearchViewModel
    @StateObject private var clipboardVM: ClipboardBannerViewModel
    @State private var selectedTab: NaviTab = .map
    @Environment(\.scenePhase) private var scenePhase

    public init(
        onboardingVM: OnboardingViewModel,
        mapRoutingVM: MapRoutingViewModel,
        searchVM: SearchViewModel,
        clipboardVM: ClipboardBannerViewModel
    ) {
        _onboardingVM = StateObject(wrappedValue: onboardingVM)
        _mapRoutingVM = StateObject(wrappedValue: mapRoutingVM)
        _searchVM = StateObject(wrappedValue: searchVM)
        _clipboardVM = StateObject(wrappedValue: clipboardVM)
    }

    public var body: some View {
        if !onboardingVM.isCompleted {
            OnboardingView(viewModel: onboardingVM, onCompleted: {})
        } else {
            VStack(spacing: 0) {
                if selectedTab != .share, let detectedUrl = clipboardVM.detectedUrl {
                    ClipboardBannerView(
                        detectedUrl: detectedUrl,
                        onNavigate: {
                            Task { @MainActor in
                                await clipboardVM.acceptDetectedClipboardLink()
                                if let outcome = clipboardVM.lastOutcome {
                                    handleShareOutcome(outcome)
                                }
                            }
                        },
                        onDismiss: { clipboardVM.dismissBanner() }
                    )
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
                }

                TabView(selection: $selectedTab) {
                    MapRoutingView(viewModel: mapRoutingVM)
                        .tabItem { Label("Bản đồ", systemImage: "map") }
                        .tag(NaviTab.map)

                    SearchView(viewModel: searchVM) { place in
                        selectedTab = .map
                        Task { @MainActor in
                            await mapRoutingVM.planRoute(
                                origin: GeoPoint(lat: 10.7769, lon: 106.7009),
                                destination: GeoPoint(lat: place.lat, lon: place.lon)
                            )
                        }
                    }
                    .tabItem { Label("Tìm kiếm", systemImage: "magnifyingglass") }
                    .tag(NaviTab.search)

                    ShareExtensionView(clipboardViewModel: clipboardVM) { outcome in
                        handleShareOutcome(outcome)
                    }
                    .tabItem { Label("Chia sẻ", systemImage: "square.and.arrow.up") }
                    .tag(NaviTab.share)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    clipboardVM.checkClipboardOnForeground()
                }
            }
        }
    }

    @MainActor
    private func handleShareOutcome(_ outcome: ShareParseOutcome) {
        switch outcome {
        case .singleDestination(let dest, _):
            selectedTab = .map
            Task { @MainActor in
                await mapRoutingVM.planRoute(
                    origin: GeoPoint(lat: 10.7769, lon: 106.7009),
                    destination: dest
                )
            }
        case .multiWaypointRoute(let origin, let via, let dest, _):
            selectedTab = .map
            Task { @MainActor in
                await mapRoutingVM.planRoute(origin: origin, destination: dest, viaPoints: via)
            }
        case .placeSearchFallback(let query, _):
            selectedTab = .search
            searchVM.onQueryChanged(query)
        }
    }
}

#if NAVI_APP_EXECUTABLE
@main
#endif
public struct NaviMobileApp: App {
    private let coreSession: NaviCoreSession
    private let apiClient: NaviApiClient

    public init() {
        let cfg = SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-dev-token",
            deviceProfileJson: #"{"model_id":"xiaomi.band9"}"#
        )
        self.coreSession = (try? NaviCoreSession(config: cfg)) ?? {
            fatalError("Default NaviCoreSession configuration must remain valid")
        }()
        self.apiClient = NaviApiClient(deviceToken: cfg.deviceToken)
    }

    public var body: some Scene {
        WindowGroup {
            NaviRootView(
                onboardingVM: OnboardingViewModel(store: UserDefaultsOnboardingStore()),
                mapRoutingVM: MapRoutingViewModel(coreSession: coreSession, apiClient: apiClient),
                searchVM: SearchViewModel(apiClient: apiClient),
                clipboardVM: ClipboardBannerViewModel()
            )
        }
    }
}
