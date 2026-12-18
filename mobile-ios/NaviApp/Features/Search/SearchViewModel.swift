import Combine
import Foundation
import NaviCoreStub

public enum SearchConfig {
    public static let defaultDebounceMs: UInt64 = 320
    public static let minDebounceMs: UInt64 = 300
    public static let maxDebounceMs: UInt64 = 350
    public static let minQueryLength: Int = 2
    public static let cacheTTLSeconds: TimeInterval = 86_400
}

public protocol OfflinePlaceSearchProviding {
    func searchOffline(normalizedQuery: String, includeLegacy63: Bool, limit: Int) -> [SearchPlaceItem]
}

public struct BundledOfflinePlaceStore: OfflinePlaceSearchProviding {
    private static let stopWords: Set<String> = ["duong", "phuong", "quan", "tp", "tinh"]
    private let places: [SearchPlaceItem]

    public init(places: [SearchPlaceItem] = BundledOfflinePlaceStore.defaultPlaces) {
        self.places = places
    }

    public static let defaultPlaces: [SearchPlaceItem] = [
        SearchPlaceItem(id: "vn-hcm-01", name: "189/11 Hoàng Cầm, Thủ Đức", province34: "TP. Hồ Chí Minh", legacyProvince63: "TP. Hồ Chí Minh", lat: 10.8712, lon: 106.7689),
        SearchPlaceItem(id: "vn-hcm-02", name: "94 Nguyễn Văn Kỉnh, Thạnh Mỹ Lợi", province34: "TP. Hồ Chí Minh", legacyProvince63: "TP. Hồ Chí Minh", lat: 10.7736, lon: 106.7568),
        SearchPlaceItem(id: "vn-hp-03", name: "Cầu Tự Phú → Ngô Quyền, Hải Dương", province34: "TP. Hải Phòng", legacyProvince63: "Hải Dương", lat: 20.9470, lon: 106.2540),
        SearchPlaceItem(id: "vn-lc-04", name: "011 Soi Tiền, QL.4D Lào Cai", province34: "Lào Cai", legacyProvince63: "Lào Cai", lat: 22.4856, lon: 103.9707),
        SearchPlaceItem(id: "vn-kh-05", name: "Trần Phú, Nha Trang, Khánh Hòa", province34: "Khánh Hòa", legacyProvince63: "Khánh Hòa", lat: 12.2388, lon: 109.1967),
    ]

    public func searchOffline(normalizedQuery: String, includeLegacy63: Bool, limit: Int) -> [SearchPlaceItem] {
        let tokens = normalizedQuery.split(separator: " ").map(String.init).filter { !Self.stopWords.contains($0) }
        let matched = places.compactMap { place -> SearchPlaceItem? in
            let legacyPart = includeLegacy63 ? (place.legacyProvince63 ?? "") : ""
            let haystack = normalizeVnQuery(rawQuery: "\(place.name) \(place.province34) \(legacyPart)")
            guard tokens.isEmpty || tokens.allSatisfy({ haystack.contains($0) }) else { return nil }
            return SearchPlaceItem(
                id: place.id,
                name: place.name,
                province34: place.province34,
                legacyProvince63: includeLegacy63 ? place.legacyProvince63 : nil,
                lat: place.lat,
                lon: place.lon
            )
        }
        return Array(matched.prefix(max(1, limit)))
    }
}

@MainActor
public final class SearchViewModel: ObservableObject {
    @Published public var query: String = ""
    @Published public var includeLegacy63: Bool = true
    @Published public private(set) var results: [SearchPlaceItem] = []
    @Published public private(set) var isSearching: Bool = false
    @Published public private(set) var servedFromCache: Bool = false
    @Published public private(set) var servedOffline: Bool = false
    @Published public private(set) var bannerError: LocalizedNaviError?
    @Published public private(set) var expandedSearchPrompted: Bool = false

    public let debounceMs: UInt64
    private let apiClient: NaviApiClientProtocol
    private let cache: SearchLRUCache
    private let offlineStore: OfflinePlaceSearchProviding
    private let catalog: NaviErrorCatalog
    private let sleepMs: @MainActor (UInt64) async throws -> Void
    private var pendingTask: Task<Void, Never>?

    public init(
        apiClient: NaviApiClientProtocol,
        cache: SearchLRUCache = SearchLRUCache(ttlSeconds: SearchConfig.cacheTTLSeconds),
        offlineStore: OfflinePlaceSearchProviding = BundledOfflinePlaceStore(),
        catalog: NaviErrorCatalog = .shared,
        debounceMs: UInt64 = SearchConfig.defaultDebounceMs,
        sleepOverride: (@MainActor (UInt64) async throws -> Void)? = nil
    ) {
        self.apiClient = apiClient
        self.cache = cache
        self.offlineStore = offlineStore
        self.catalog = catalog
        self.debounceMs = min(SearchConfig.maxDebounceMs, max(SearchConfig.minDebounceMs, debounceMs))
        self.sleepMs = sleepOverride ?? { ms in try await Task.sleep(nanoseconds: ms * 1_000_000) }
    }

    public func onQueryChanged(_ newQuery: String, scenario: String? = nil) {
        if query != newQuery { query = newQuery }
        expandedSearchPrompted = false
        pendingTask?.cancel()

        let normalized = normalizeVnQuery(rawQuery: newQuery)
        guard normalized.count >= SearchConfig.minQueryLength else {
            clearState()
            return
        }

        let delay = debounceMs
        let sleepFn = sleepMs
        pendingTask = Task { [weak self] in
            do {
                try await sleepFn(delay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            await self.executeSearchNow(rawQuery: newQuery, scenario: scenario)
        }
    }

    public func submitDebounced(rawQuery: String, scenario: String? = nil) async {
        onQueryChanged(rawQuery, scenario: scenario)
        await pendingTask?.value
    }

    public func executeSearchNow(rawQuery: String, scenario: String? = nil) async {
        let normalized = normalizeVnQuery(rawQuery: rawQuery)
        guard normalized.count >= SearchConfig.minQueryLength else {
            clearState()
            return
        }

        let legacy = includeLegacy63
        let cacheKey = SearchCacheKey(normalizedQuery: normalized, includeLegacy63: legacy)
        if let cached = cache.get(for: cacheKey) {
            results = cached
            servedFromCache = true
            servedOffline = false
            bannerError = nil
            isSearching = false
            return
        }

        isSearching = true
        servedFromCache = false
        defer { isSearching = false }

        do {
            let response = try await apiClient.searchPlaces(
                query: rawQuery,
                limit: 5,
                includeLegacy63: legacy,
                near: nil,
                scenario: scenario
            )
            guard !Task.isCancelled else { return }
            cache.set(response.items, for: cacheKey)
            results = response.items
            servedOffline = false
            bannerError = nil
        } catch is CancellationError {
            return
        } catch let apiErr as NaviApiError {
            guard !Task.isCancelled else { return }
            if apiErr.shouldFallbackOffline {
                results = offlineStore.searchOffline(normalizedQuery: normalized, includeLegacy63: legacy, limit: 5)
                servedOffline = true
                bannerError = apiErr.statusCode == 429
                    ? catalog.resolve(.searchRateLimited)
                    : catalog.resolve(.searchOfflineFallback)
            } else {
                results = []
                servedOffline = false
                bannerError = apiErr.localized
            }
        } catch {
            guard !Task.isCancelled else { return }
            results = offlineStore.searchOffline(normalizedQuery: normalized, includeLegacy63: legacy, limit: 5)
            servedOffline = true
            bannerError = catalog.resolve(.searchOfflineFallback)
        }
    }

    public func triggerExpandedSearch() {
        expandedSearchPrompted = true
    }

    private func clearState() {
        results = []
        isSearching = false
        servedFromCache = false
        servedOffline = false
        bannerError = nil
    }
}
