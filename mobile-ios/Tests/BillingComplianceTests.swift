import Foundation
import StoreKit
import SwiftUI
import UIKit
import XCTest
@testable import NaviApp

private final class BillingStubURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var _handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var _requests: [URLRequest] = []

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        _handler = nil; _requests = []
    }

    static func setHandler(_ h: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock(); defer { lock.unlock() }
        _handler = h
    }

    static var requests: [URLRequest] { lock.lock(); defer { lock.unlock() }; return _requests }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self._requests.append(request)
        let h = Self._handler
        Self.lock.unlock()

        guard let h else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try h(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class MockAppleIapStore: AppleIapStoreProtocol, @unchecked Sendable {
    private let lock = NSLock()
    var canMakePayments: Bool
    var availableProducts: [AppleIapProductInfo]
    var purchaseResult: AppleIapPurchaseOutcome
    var loadError: Error?
    var restoreHasPro: Bool
    private var _purchaseCallCount = 0
    private var _restoreCallCount = 0

    var purchaseCallCount: Int { lock.lock(); defer { lock.unlock() }; return _purchaseCallCount }
    var restoreCallCount: Int { lock.lock(); defer { lock.unlock() }; return _restoreCallCount }

    init(
        canMakePayments: Bool = true,
        availableProducts: [AppleIapProductInfo] = [
            AppleIapProductInfo(id: "vn.navi.pro.monthly", displayNameVi: "Navi Pro Tháng", displayPrice: "29.000 ₫"),
            AppleIapProductInfo(id: "vn.navi.basic.lifetime", displayNameVi: "Navi Cơ bản Trọn đời", displayPrice: "89.000 ₫"),
        ],
        purchaseResult: AppleIapPurchaseOutcome = .purchased,
        restoreHasPro: Bool = true
    ) {
        self.canMakePayments = canMakePayments
        self.availableProducts = availableProducts
        self.purchaseResult = purchaseResult
        self.restoreHasPro = restoreHasPro
    }

    func loadProducts(ids: [String]) async throws -> [AppleIapProductInfo] {
        if let loadError { throw loadError }
        return availableProducts.filter { ids.contains($0.id) }
    }

    func purchase(productId: String) async -> AppleIapPurchaseOutcome {
        lock.lock(); _purchaseCallCount += 1; lock.unlock()
        guard canMakePayments else { return .paymentNotAllowed }
        return purchaseResult
    }

    func restorePurchases() async throws -> Bool {
        lock.lock(); _restoreCallCount += 1; lock.unlock()
        if !canMakePayments { throw SKError(.paymentNotAllowed) }
        return restoreHasPro
    }
}

final class BillingComplianceTests: XCTestCase {
    private var sessions: [URLSession] = []

    private func makeAuthClient() -> NaviAuthApiClient {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [BillingStubURLProtocol.self]
        let session = URLSession(configuration: cfg)
        sessions.append(session)
        return NaviAuthApiClient(baseURL: URL(string: "http://127.0.0.1:8089")!, deviceToken: "ios-billing-token", session: session)
    }

    override func setUp() { super.setUp(); BillingStubURLProtocol.reset() }

    override func tearDown() {
        sessions.forEach { $0.invalidateAndCancel() }
        sessions.removeAll()
        BillingStubURLProtocol.reset()
        super.tearDown()
    }

    @MainActor
    func testNonIapTrialSucceedsWhenScreenTimeRestrictsIapAndBannerOpensGuide() async {
        BillingStubURLProtocol.setHandler { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"{"access_token":"acc-trial-01","refresh_token":"ref-trial-01","trial_expires_at":"2026-12-25T23:59:59Z"}"#.utf8))
        }
        let restrictedStore = MockAppleIapStore(canMakePayments: false, purchaseResult: .paymentNotAllowed)
        let vm = BillingViewModel(authClient: makeAuthClient(), appleStore: restrictedStore, deviceId: "iphone-device-123456")

        await vm.startNonIapTrial()
        XCTAssertEqual(restrictedStore.purchaseCallCount, 0)
        XCTAssertEqual(vm.entitlement.tier, .trial)
        XCTAssertEqual(BillingStubURLProtocol.requests.last?.value(forHTTPHeaderField: "X-Device-Token"), "ios-billing-token")

        await vm.purchaseAppleProduct(id: "vn.navi.pro.monthly")
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.billingIapRestricted.rawValue)

        // Tapping CTA on BILLING_IAP_RESTRICTED opens guide sheet without overwriting error
        await vm.handleBannerPrimaryAction()
        XCTAssertTrue(vm.isScreenTimeGuidePresented)
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.billingIapRestricted.rawValue)

        // SKError.paymentNotAllowed on restore maps cleanly to BILLING_IAP_RESTRICTED
        await vm.restoreApplePurchases()
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.billingIapRestricted.rawValue)
    }

    @MainActor
    func testPurchaseProRestoreCancellationAndSilentTokenRotation() async {
        let store = MockAppleIapStore(canMakePayments: true, purchaseResult: .purchased, restoreHasPro: true)
        store.loadError = CancellationError()
        let vm = BillingViewModel(authClient: makeAuthClient(), appleStore: store, deviceId: "iphone-device-123456")

        await vm.loadAppleProducts()
        XCTAssertNil(vm.bannerError, "CancellationError must not trigger fake error banner")

        store.loadError = nil
        await vm.loadAppleProducts()
        XCTAssertEqual(vm.products.count, 2)

        await vm.purchaseAppleProduct(id: "vn.navi.pro.monthly")
        XCTAssertEqual(vm.entitlement.tier, .pro)
        XCTAssertNil(vm.bannerError)

        await vm.restoreApplePurchases()
        XCTAssertEqual(store.restoreCallCount, 1)
        XCTAssertEqual(vm.entitlement.tier, .pro)

        // Cross-platform 3.1.3(b) sync with silent 401 token rotation
        var attempt = 0
        BillingStubURLProtocol.setHandler { req in
            let path = req.url?.path ?? ""
            if path == "/v1/entitlements" {
                attempt += 1
                if attempt == 1 {
                    return (HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!,
                            Data(#"{"error_code":"AUTH_SESSION_EXPIRED","retryable":true,"fallback_offline":false}"#.utf8))
                }
                return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        Data(#"{"tier":"pro","active_until":"2027-12-18T23:59:59Z"}"#.utf8))
            }
            return (HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                    Data(#"{"access_token":"acc-rotated","refresh_token":"ref-rotated","trial_expires_at":null}"#.utf8))
        }
        let tokenStore = InMemoryAuthTokenStore(accessToken: "acc-expired", refreshToken: "ref-valid")
        let syncVm = BillingViewModel(authClient: makeAuthClient(), appleStore: store, tokenStore: tokenStore, deviceId: "iphone-device-123456")

        await syncVm.syncAccountEntitlements()
        XCTAssertEqual(syncVm.entitlement.tier, .pro)
        XCTAssertEqual(tokenStore.accessToken, "acc-rotated")
        XCTAssertEqual(BillingStubURLProtocol.requests.last?.value(forHTTPHeaderField: "Authorization"), "Bearer acc-rotated")
    }

    @MainActor
    func testExpiredRefreshTokenShowsAuthSessionExpiredWithReLoginCta() async {
        BillingStubURLProtocol.setHandler { req in
            let resp = HTTPURLResponse(url: req.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (resp, Data(#"{"error_code":"AUTH_SESSION_EXPIRED","retryable":true,"fallback_offline":false}"#.utf8))
        }
        let tokenStore = InMemoryAuthTokenStore(accessToken: "acc-expired", refreshToken: "expired")
        let vm = BillingViewModel(authClient: makeAuthClient(), appleStore: MockAppleIapStore(), tokenStore: tokenStore, deviceId: "iphone-device-123456")

        await vm.syncAccountEntitlements()
        XCTAssertNil(tokenStore.accessToken)
        XCTAssertEqual(vm.bannerError?.code, NaviErrorCode.authSessionExpired.rawValue)
        XCTAssertEqual(vm.bannerError?.ctaVi, "Đăng nhập lại ngay")
    }

    @MainActor
    func testBillingContentViewRendersAtDynamicType200Percent() async {
        let vm = BillingViewModel(authClient: makeAuthClient(), appleStore: MockAppleIapStore(), deviceId: "iphone-device-123456")
        await vm.loadAppleProducts()
        let content = BillingContentView(viewModel: vm)

        let compactHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium; compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(a11ySize.height, compactSize.height)
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)
    }
}
