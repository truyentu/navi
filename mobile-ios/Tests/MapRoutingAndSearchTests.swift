import Foundation
import XCTest
@testable import NaviApp
import NaviCoreStub

private final class StubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var _handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var _lastRequest: URLRequest?
    private static var _lastBody: Data?
    private static var _requestCount: Int = 0

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        _handler = nil; _lastRequest = nil; _lastBody = nil; _requestCount = 0
    }

    static func setHandler(_ h: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock(); defer { lock.unlock() }
        _handler = h
    }

    static var lastRequest: URLRequest? { lock.lock(); defer { lock.unlock() }; return _lastRequest }
    static var lastBody: Data? { lock.lock(); defer { lock.unlock() }; return _lastBody }
    static var requestCount: Int { lock.lock(); defer { lock.unlock() }; return _requestCount }

    private static func readBody(of req: URLRequest) -> Data? {
        if let body = req.httpBody { return body }
        guard let stream = req.httpBodyStream else { return nil }
        stream.open(); defer { stream.close() }
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let n = stream.read(&buf, maxLength: buf.count)
            if n <= 0 { break }
            data.append(buf, count: n)
        }
        return data.isEmpty ? nil : data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let body = Self.readBody(of: request)
        Self.lock.lock()
        Self._requestCount += 1
        Self._lastRequest = request
        Self._lastBody = body
        let h = Self._handler
        Self.lock.unlock()

        guard let h else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try h(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class MapRoutingAndSearchTests: XCTestCase {
    private var activeSessions: [URLSession] = []

    private func makeClient() -> NaviApiClient {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: cfg)
        activeSessions.append(session)
        return NaviApiClient(baseURL: URL(string: "http://127.0.0.1:8089")!, deviceToken: "dev-token-ios-01", session: session)
    }

    private func respond(status: Int, json: String) {
        StubURLProtocol.setHandler { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (resp, Data(json.utf8))
        }
    }

    private func makeCoreSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-test-token",
            deviceProfileJson: #"{"model_id":"xiaomi.band9"}"#
        ))
    }

    override func setUp() {
        super.setUp()
        StubURLProtocol.reset()
    }

    override func tearDown() {
        activeSessions.forEach { $0.invalidateAndCancel() }
        activeSessions.removeAll()
        StubURLProtocol.reset()
        super.tearDown()
    }

    func testMapLibreConfigDisables1Point1Lag() {
        let defaultCfg = MapLibreViewportConfig()
        XCTAssertLessThanOrEqual(defaultCfg.trackingAnimationDurationMultiplier, 0.25)
        XCTAssertTrue(defaultCfg.isLagDisabled)
        XCTAssertTrue(defaultCfg.prefersForwardExtrapolation)
        XCTAssertTrue(defaultCfg.autoDayNightTheme)

        let clampedCfg = MapLibreViewportConfig(trackingAnimationDurationMultiplier: 1.1)
        XCTAssertLessThanOrEqual(clampedCfg.trackingAnimationDurationMultiplier, 0.25)
        XCTAssertTrue(clampedCfg.isLagDisabled)
    }

    @MainActor
    func testMapRoutingSuccessAndOptionalOpenApiDefaults() async throws {
        let routeJson = #"{"routes":[{"distance_m":6400,"duration_s":920,"polyline6":"_p~iF~ps|U_ulLnnqC","steps":[{"maneuver_id":3,"distance_m":180,"street_name":"189/11 Hoàng Cầm","location":{"lat":10.8712,"lon":106.7689}}],"has_last_mile_walk":true,"last_mile_walk_m":45},{"distance_m":7100,"duration_s":1050,"polyline6":"_p~iF~ps|U_aaAaaA","steps":[{"maneuver_id":1,"distance_m":1200,"street_name":"Xa lộ Hà Nội","location":{"lat":10.8,"lon":106.73}}]}]}"#
        respond(status: 200, json: routeJson)
        let vm = MapRoutingViewModel(coreSession: try makeCoreSession(), apiClient: makeClient())

        await vm.planRoute(origin: GeoPoint(lat: 10.7769, lon: 106.7009), destination: GeoPoint(lat: 10.8712, lon: 106.7689))

        XCTAssertEqual(StubURLProtocol.lastRequest?.httpMethod, "POST")
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.path, "/v1/route")
        XCTAssertEqual(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "X-Device-Token"), "dev-token-ios-01")
        let sentBody = try XCTUnwrap(StubURLProtocol.lastBody)
        let decodedReq = try JSONDecoder().decode(RouteApiRequest.self, from: sentBody)
        XCTAssertEqual(decodedReq.mode, "motorcycle")

        XCTAssertFalse(vm.servedOffline)
        XCTAssertNil(vm.bannerError)
        XCTAssertEqual(vm.candidates.count, 2)
        XCTAssertEqual(vm.candidates[0].steps[0].roundaboutExit, 0)
        XCTAssertTrue(vm.candidates[0].hasLastMileWalk)
        XCTAssertFalse(vm.candidates[1].hasLastMileWalk)
        XCTAssertEqual(vm.candidates[1].lastMileWalkM, 0)
        XCTAssertFalse(vm.candidates[0].regulations.isEmpty)

        let tripId = vm.startSelectedTrip()
        XCTAssertNotNil(tripId)
        vm.stopActiveTrip()
        XCTAssertNil(vm.activeTripId)
    }

    @MainActor
    func testMapRouting400RouteNoPathDoesNotFallbackOffline() async throws {
        respond(status: 400, json: #"{"error_code":"ROUTE_NO_PATH","upstream_code":442,"retryable":false,"fallback_offline":false}"#)
        let vm = MapRoutingViewModel(coreSession: try makeCoreSession(), apiClient: makeClient())
        await vm.planRoute(origin: GeoPoint(lat: 10.7769, lon: 106.7009), destination: GeoPoint(lat: 10.8712, lon: 106.7689), scenario: "442")

        XCTAssertFalse(vm.servedOffline)
        XCTAssertTrue(vm.candidates.isEmpty)
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.routeNoPath.rawValue)
    }

    @MainActor
    func testMapRouting503And429FallbackToOfflineCoreSession() async throws {
        for (status, code) in [(503, "NET_SERVER_ERROR"), (429, "NET_RATE_LIMITED")] {
            respond(status: status, json: #"{"error_code":"\#(code)","retryable":true,"fallback_offline":true,"retry_after_s":3}"#)
            let vm = MapRoutingViewModel(coreSession: try makeCoreSession(), apiClient: makeClient())
            await vm.planRoute(origin: GeoPoint(lat: 10.7769, lon: 106.7009), destination: GeoPoint(lat: 10.8712, lon: 106.7689))

            XCTAssertTrue(vm.servedOffline, "Expected offline fallback for HTTP \(status)")
            XCTAssertFalse(vm.candidates.isEmpty)
            XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.routeOfflineFallback.rawValue)
        }
    }

    func testSearchLRUCache24HourTTLAndEviction() {
        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let cache = SearchLRUCache(capacity: 2, ttlSeconds: SearchConfig.cacheTTLSeconds) { now }
        let k1 = SearchCacheKey(normalizedQuery: "hoang cam", includeLegacy63: true)
        let k2 = SearchCacheKey(normalizedQuery: "hai duong", includeLegacy63: true)
        let k3 = SearchCacheKey(normalizedQuery: "nha trang", includeLegacy63: true)
        let p1 = [SearchPlaceItem(id: "1", name: "189/11 Hoàng Cầm", province34: "TP. Hồ Chí Minh", legacyProvince63: "TP. Hồ Chí Minh", lat: 10.87, lon: 106.76)]
        let p2 = [SearchPlaceItem(id: "2", name: "Ngô Quyền", province34: "TP. Hải Phòng", legacyProvince63: "Hải Dương", lat: 20.94, lon: 106.25)]
        let p3 = [SearchPlaceItem(id: "3", name: "Trần Phú", province34: "Khánh Hòa", legacyProvince63: "Khánh Hòa", lat: 12.23, lon: 109.19)]

        cache.set(p1, for: k1); cache.set(p2, for: k2)
        XCTAssertEqual(cache.get(for: k1), p1)
        cache.set(p3, for: k3)
        XCTAssertNil(cache.get(for: k2))
        XCTAssertEqual(cache.get(for: k1), p1)
        now = now.addingTimeInterval(86_340); XCTAssertEqual(cache.get(for: k1), p1)
        now = now.addingTimeInterval(120); XCTAssertNil(cache.get(for: k1))
    }

    @MainActor
    func testSearchDebounceCacheHit429FallbackAnd401AuthError() async {
        respond(status: 200, json: #"{"items":[{"id":"vn-hp-03","name":"Cầu Tự Phú → Ngô Quyền, Hải Dương","province_34":"TP. Hải Phòng","legacy_province_63":"Hải Dương","lat":20.9470,"lon":106.2540}]}"#)
        var recordedDelays: [UInt64] = []
        let vm = SearchViewModel(apiClient: makeClient(), cache: SearchLRUCache(), sleepOverride: { recordedDelays.append($0) })

        await vm.executeSearchNow(rawQuery: "H")
        XCTAssertEqual(StubURLProtocol.requestCount, 0)

        await vm.submitDebounced(rawQuery: "Đường Hải Dương")
        XCTAssertEqual(recordedDelays.last, SearchConfig.defaultDebounceMs)
        XCTAssertEqual(StubURLProtocol.requestCount, 1)
        XCTAssertEqual(vm.results.first?.provinceDisplayVi, "TP. Hải Phòng (Hải Dương cũ)")

        await vm.submitDebounced(rawQuery: "duong hai duong")
        XCTAssertEqual(StubURLProtocol.requestCount, 1)
        XCTAssertTrue(vm.servedFromCache)

        respond(status: 429, json: #"{"error_code":"SEARCH_RATE_LIMITED","retryable":true,"fallback_offline":true,"retry_after_s":2}"#)
        await vm.submitDebounced(rawQuery: "Hoàng Cầm")
        XCTAssertTrue(vm.servedOffline)
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.searchRateLimited.rawValue)

        respond(status: 401, json: #"{"error_code":"AUTH_SESSION_EXPIRED","retryable":true,"fallback_offline":false}"#)
        await vm.submitDebounced(rawQuery: "Lào Cai")
        XCTAssertFalse(vm.servedOffline)
        XCTAssertTrue(vm.results.isEmpty)
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.authSessionExpired.rawValue)
    }

    @MainActor
    func testSearchCancelsSupersededDebouncedQuery() async {
        respond(status: 200, json: #"{"items":[{"id":"vn-kh-05","name":"Trần Phú, Nha Trang","province_34":"Khánh Hòa","legacy_province_63":"Khánh Hòa","lat":12.2388,"lon":109.1967}]}"#)
        let vm = SearchViewModel(apiClient: makeClient(), cache: SearchLRUCache(), sleepOverride: { _ in try await Task.sleep(nanoseconds: 40_000_000) })

        vm.onQueryChanged("Hoàng Cầm")
        await vm.submitDebounced(rawQuery: "Trần Phú")

        XCTAssertEqual(StubURLProtocol.requestCount, 1)
        XCTAssertEqual(vm.results.first?.id, "vn-kh-05")
    }
}
