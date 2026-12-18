import SwiftUI
import NaviCoreStub

public protocol NaviCoreSessionProtocol {
    func planRoute(req: RouteRequest) throws -> RoutePlanResult
    func startTrip(routeIndex: UInt32) throws -> UInt16
    func stopTrip()
    func startFreeRide() -> UInt16
    func getTripSnapshot() -> TripSnapshot
    func pushSensorSample(sample: SensorSample)
    func setHapticSettings(settings: HapticSettings)
    func addPersonalPin(pin: PersonalPinInput)
    func checkRouteRegulations(polyline6: String, epochSec: Int64) -> [RegulationNotice]
}

extension NaviCoreSession: NaviCoreSessionProtocol {}

public enum NaviTab: Hashable {
    case map
    case search
    case watch
    case journal
    case billing
}

public struct NaviRootView: View {
    @StateObject private var onboardingVM: OnboardingViewModel
    @StateObject private var mapRoutingVM: MapRoutingViewModel
    @StateObject private var searchVM: SearchViewModel
    @StateObject private var clipboardVM: ClipboardBannerViewModel
    @StateObject private var watchVM: WatchDashboardViewModel
    @StateObject private var journalVM: RideJournalViewModel
    @StateObject private var billingVM: BillingViewModel
    @State private var selectedTab: NaviTab = .map
    @State private var isShareSheetPresented: Bool = false
    @Environment(\.scenePhase) private var scenePhase

    public init(
        onboardingVM: OnboardingViewModel,
        mapRoutingVM: MapRoutingViewModel,
        searchVM: SearchViewModel,
        clipboardVM: ClipboardBannerViewModel,
        watchVM: WatchDashboardViewModel,
        journalVM: RideJournalViewModel,
        billingVM: BillingViewModel
    ) {
        _onboardingVM = StateObject(wrappedValue: onboardingVM)
        _mapRoutingVM = StateObject(wrappedValue: mapRoutingVM)
        _searchVM = StateObject(wrappedValue: searchVM)
        _clipboardVM = StateObject(wrappedValue: clipboardVM)
        _watchVM = StateObject(wrappedValue: watchVM)
        _journalVM = StateObject(wrappedValue: journalVM)
        _billingVM = StateObject(wrappedValue: billingVM)
    }

    public var body: some View {
        if !onboardingVM.isCompleted {
            OnboardingView(viewModel: onboardingVM, onCompleted: {})
        } else {
            VStack(spacing: 0) {
                if let detectedUrl = clipboardVM.detectedUrl {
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

                    WatchDashboardView(viewModel: watchVM)
                        .tabItem { Label("Đồng hồ", systemImage: "applewatch") }
                        .tag(NaviTab.watch)

                    RideJournalView(viewModel: journalVM)
                        .tabItem { Label("Nhật ký", systemImage: "road.lanes") }
                        .tag(NaviTab.journal)

                    BillingView(viewModel: billingVM)
                        .tabItem { Label("Tài khoản", systemImage: "person.crop.circle") }
                        .tag(NaviTab.billing)
                }
            }
            .sheet(isPresented: $isShareSheetPresented) {
                ShareExtensionView(clipboardViewModel: clipboardVM) { outcome in
                    isShareSheetPresented = false
                    handleShareOutcome(outcome)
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
                await mapRoutingVM.planRoute(origin: GeoPoint(lat: 10.7769, lon: 106.7009), destination: dest)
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
    private let authClient: NaviAuthApiClient
    private let journalStore: SQLiteRideJournalStore?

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
        self.authClient = NaviAuthApiClient(deviceToken: cfg.deviceToken)
        self.journalStore = Self.makeLocalJournalStore()
    }

    public var body: some Scene {
        WindowGroup {
            NaviRootView(
                onboardingVM: OnboardingViewModel(store: UserDefaultsOnboardingStore()),
                mapRoutingVM: MapRoutingViewModel(
                    coreSession: coreSession,
                    apiClient: apiClient,
                    locationService: BackgroundLocationService(coreSession: coreSession)
                ),
                searchVM: SearchViewModel(apiClient: apiClient),
                clipboardVM: ClipboardBannerViewModel(),
                watchVM: WatchDashboardViewModel(coreSession: coreSession),
                journalVM: RideJournalViewModel(store: journalStore),
                billingVM: BillingViewModel(
                    authClient: authClient,
                    tokenStore: UserDefaultsAuthTokenStore(),
                    deviceId: "ios-dev-device-001"
                )
            )
        }
    }

    private static func makeLocalJournalStore() -> SQLiteRideJournalStore? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return try? SQLiteRideJournalStore(databaseURL: dir.appendingPathComponent("navi_ride_journal.sqlite"))
    }
}
