import Combine
import Foundation
import StoreKit

public struct AppleIapProductInfo: Equatable, Identifiable, Sendable {
    public let id: String
    public let displayNameVi: String
    public let displayPrice: String

    public init(id: String, displayNameVi: String, displayPrice: String) {
        self.id = id; self.displayNameVi = displayNameVi; self.displayPrice = displayPrice
    }
}

public enum AppleIapPurchaseOutcome: Equatable, Sendable {
    case purchased
    case cancelled
    case pending
    case paymentNotAllowed
    case failed
}

public protocol AppleIapStoreProtocol: Sendable {
    var canMakePayments: Bool { get }
    func loadProducts(ids: [String]) async throws -> [AppleIapProductInfo]
    func purchase(productId: String) async -> AppleIapPurchaseOutcome
    func restorePurchases() async throws -> Bool
}

public final class StoreKit2AppleIapStore: AppleIapStoreProtocol {
    public init() {}

    public var canMakePayments: Bool { AppStore.canMakePayments }

    public func loadProducts(ids: [String]) async throws -> [AppleIapProductInfo] {
        let products = try await Product.products(for: ids)
        return products.map {
            AppleIapProductInfo(id: $0.id, displayNameVi: $0.displayName, displayPrice: $0.displayPrice)
        }
    }

    public func purchase(productId: String) async -> AppleIapPurchaseOutcome {
        guard AppStore.canMakePayments else { return .paymentNotAllowed }
        do {
            let products = try await Product.products(for: [productId])
            guard let product = products.first else { return .failed }
            let result = try await product.purchase()
            switch result {
            case .success(let verification):
                if case .verified(let tx) = verification {
                    await tx.finish()
                    return .purchased
                }
                return .failed
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failed
            }
        } catch Product.PurchaseError.purchaseNotAllowed {
            return .paymentNotAllowed
        } catch let skErr as SKError where skErr.code == .paymentNotAllowed {
            return .paymentNotAllowed
        } catch {
            return .failed
        }
    }

    public func restorePurchases() async throws -> Bool {
        try await AppStore.sync()
        for await result in Transaction.currentEntitlements {
            if case .verified = result { return true }
        }
        return false
    }
}

public protocol AuthTokenPersistence: AnyObject {
    var accessToken: String? { get set }
    var refreshToken: String? { get set }
}

public final class InMemoryAuthTokenStore: AuthTokenPersistence {
    public var accessToken: String?
    public var refreshToken: String?

    public init(accessToken: String? = nil, refreshToken: String? = nil) {
        self.accessToken = accessToken; self.refreshToken = refreshToken
    }
}

// Wave 1 persistence; migrate to iOS Keychain in release hardening
public final class UserDefaultsAuthTokenStore: AuthTokenPersistence {
    private let defaults: UserDefaults
    private let accessKey: String
    private let refreshKey: String

    public init(defaults: UserDefaults = .standard, prefix: String = "vn.navi.auth.v1") {
        self.defaults = defaults
        self.accessKey = "\(prefix).access"
        self.refreshKey = "\(prefix).refresh"
    }

    public var accessToken: String? {
        get { defaults.string(forKey: accessKey) }
        set { defaults.set(newValue, forKey: accessKey) }
    }

    public var refreshToken: String? {
        get { defaults.string(forKey: refreshKey) }
        set { defaults.set(newValue, forKey: refreshKey) }
    }
}

@MainActor
public final class BillingViewModel: ObservableObject {
    public static let defaultProductIds = ["vn.navi.basic.lifetime", "vn.navi.pro.monthly"]

    @Published public private(set) var entitlement: EntitlementResponse = EntitlementResponse(tier: .free)
    @Published public private(set) var products: [AppleIapProductInfo] = []
    @Published public private(set) var isBusy: Bool = false
    @Published public private(set) var statusNoteVi: String?
    @Published public private(set) var bannerError: LocalizedNaviError?
    @Published public var isScreenTimeGuidePresented: Bool = false

    private let authClient: NaviAuthApiClientProtocol
    private let appleStore: AppleIapStoreProtocol
    private let tokenStore: AuthTokenPersistence
    private let deviceId: String
    private let catalog: NaviErrorCatalog

    public init(
        authClient: NaviAuthApiClientProtocol,
        appleStore: AppleIapStoreProtocol = StoreKit2AppleIapStore(),
        tokenStore: AuthTokenPersistence = InMemoryAuthTokenStore(),
        deviceId: String,
        catalog: NaviErrorCatalog = .shared
    ) {
        self.authClient = authClient; self.appleStore = appleStore
        self.tokenStore = tokenStore; self.deviceId = deviceId; self.catalog = catalog
    }

    public func loadAppleProducts() async {
        do {
            products = try await appleStore.loadProducts(ids: Self.defaultProductIds)
            if bannerError?.code == NaviErrorCode.netTlsOrHttpError.rawValue { bannerError = nil }
        } catch is CancellationError {
            return
        } catch {
            bannerError = resolveStoreError(error)
        }
    }

    public func startNonIapTrial(accountId: String? = nil) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let tokens = try await authClient.startNonIapTrial(
                TrialApiRequest(deviceId: deviceId, accountId: accountId, platform: "ios")
            )
            tokenStore.accessToken = tokens.accessToken
            tokenStore.refreshToken = tokens.refreshToken
            entitlement = EntitlementResponse(tier: .trial, activeUntil: tokens.trialExpiresAt)
            bannerError = nil
            statusNoteVi = "Đã kích hoạt dùng thử 7 ngày không phụ thuộc mua hàng trong ứng dụng."
        } catch is CancellationError {
            return
        } catch {
            bannerError = catalog.resolve(error: error)
        }
    }

    public func syncAccountEntitlements() async {
        guard !isBusy else { return }
        guard let token = tokenStore.accessToken, !token.isEmpty else {
            bannerError = catalog.resolve(.authSessionExpired)
            return
        }
        isBusy = true
        defer { isBusy = false }
        do {
            entitlement = try await authClient.getEntitlements(accessToken: token)
            bannerError = nil
            statusNoteVi = "Đã đồng bộ quyền lợi tài khoản."
        } catch is CancellationError {
            return
        } catch let apiErr as NaviApiError where apiErr.statusCode == 401 {
            await rotateAndRetryEntitlements()
        } catch {
            bannerError = catalog.resolve(error: error)
        }
    }

    public func purchaseAppleProduct(id: String) async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        let outcome = await appleStore.purchase(productId: id)
        switch outcome {
        case .purchased:
            bannerError = nil
            entitlement = EntitlementResponse(tier: .pro, activeUntil: nil)
            statusNoteVi = "Giao dịch App Store hoàn tất."
        case .paymentNotAllowed:
            bannerError = catalog.resolve(.billingIapRestricted)
        case .cancelled:
            statusNoteVi = "Đã hủy thao tác mua gói."
        case .pending:
            statusNoteVi = "Giao dịch đang chờ phê duyệt từ App Store."
        case .failed:
            bannerError = catalog.resolve(.netTlsOrHttpError)
        }
    }

    public func restoreApplePurchases() async {
        guard !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let hasActiveIap = try await appleStore.restorePurchases()
            if hasActiveIap {
                entitlement = EntitlementResponse(tier: .pro, activeUntil: nil)
                bannerError = nil
                statusNoteVi = "Đã khôi phục gói Navi Pro từ App Store."
            } else {
                statusNoteVi = "Không tìm thấy gói App Store còn hiệu lực trên tài khoản này."
            }
        } catch is CancellationError {
            return
        } catch {
            bannerError = resolveStoreError(error)
        }
    }

    public func handleBannerPrimaryAction() async {
        guard let code = bannerError?.code else { return }
        if code == NaviErrorCode.billingIapRestricted.rawValue {
            isScreenTimeGuidePresented = true
        } else if code == NaviErrorCode.authSessionExpired.rawValue {
            await startNonIapTrial()
        } else {
            bannerError = nil
        }
    }

    private func resolveStoreError(_ error: Error) -> LocalizedNaviError {
        if let skErr = error as? SKError, skErr.code == .paymentNotAllowed {
            return catalog.resolve(.billingIapRestricted)
        }
        if case Product.PurchaseError.purchaseNotAllowed = error {
            return catalog.resolve(.billingIapRestricted)
        }
        return catalog.resolve(error: error)
    }

    private func rotateAndRetryEntitlements() async {
        guard let refresh = tokenStore.refreshToken, !refresh.isEmpty else {
            bannerError = catalog.resolve(.authSessionExpired)
            return
        }
        do {
            let rotated = try await authClient.refreshSession(refreshToken: refresh)
            tokenStore.accessToken = rotated.accessToken
            tokenStore.refreshToken = rotated.refreshToken
            entitlement = try await authClient.getEntitlements(accessToken: rotated.accessToken)
            bannerError = nil
            statusNoteVi = "Đã gia hạn phiên ngầm và đồng bộ quyền lợi."
        } catch is CancellationError {
            return
        } catch {
            tokenStore.accessToken = nil
            bannerError = catalog.resolve(.authSessionExpired)
        }
    }
}
