import Foundation
#if canImport(UIKit)
import UIKit
#endif

public enum WearEngineSdkErrorCode: Int, Equatable, Sendable {
    case success = 0, genericError = 1, paramInvalid = 2, scopeUnauthorized = 8
    case appSwitchRequired = 9, deviceDisconnected = 10, sdkUnavailable = 12
    case updatingStuck30 = 30, apiMismatch40 = 40, installError47 = 47
    case peerAppNotInstalled = 200, peerAppNotRunning = 201
    case messageSendFailed = 206, messageSendSuccess = 207
}

public enum WearEngineCatalogCode: String, Equatable, Sendable {
    case huaweiWeError = "HUAWEI_WE_ERROR"
    case huaweiUpdatingStuck = "HUAWEI_UPDATING_STUCK"
    case oemAssociatedLaunchDenied = "OEM_ASSOCIATED_LAUNCH_DENIED"
}

public enum WearEngineTransferMode: Equatable, Sendable {
    case p2pMessageBase64
    case fileTransfer
}

public enum WearEngineBridgeState: String, Equatable, Sendable {
    case idle, ready, transferring, awaitingAppSwitchRecovery, updatingStuck
}

public enum WearEngineBridgeError: Error, Equatable, Sendable {
    case appSwitchRequired(code: Int)
    case sdkError(code: Int)
    case updatingStuck(stalledMs: UInt64)
    case fileTransferForbidden
    case payloadTooLarge(base64Chars: Int, limit: Int)
    case emptyPayload
    case appSwitchRetryBudgetExhausted

    public var catalogCode: WearEngineCatalogCode {
        switch self {
        case .updatingStuck:
            return .huaweiUpdatingStuck
        case .sdkError(let code) where code == 30 || code == 40 || code == 47:
            return .huaweiUpdatingStuck
        case .appSwitchRequired, .sdkError, .fileTransferForbidden,
             .payloadTooLarge, .emptyPayload, .appSwitchRetryBudgetExhausted:
            return .huaweiWeError
        }
    }
}

public enum WearEngineSendOutcome: Equatable, Sendable {
    case dispatched(base64Chars: Int)
    case queuedLatestOnly(replacedPrevious: Bool)
}

public enum IphoneRamTier: String, Equatable, Sendable {
    case constrained4GB, moderate6GB, abundant8GBPlus

    public static func classify(physicalMemoryBytes: UInt64) -> IphoneRamTier {
        if physicalMemoryBytes <= 4_500_000_000 { return .constrained4GB }
        if physicalMemoryBytes <= 6_500_000_000 { return .moderate6GB }
        return .abundant8GBPlus
    }
}

public enum BgRefreshStatus: String, Equatable, Sendable {
    case available, denied, restricted

    #if canImport(UIKit)
    public init(uiStatus: UIBackgroundRefreshStatus) {
        switch uiStatus {
        case .available: self = .available
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .restricted
        }
    }
    #endif
}

public enum BgHealthSeverity: Int, Comparable, Equatable, Sendable {
    case healthy = 0, advisory = 1, warning = 2, critical = 3
    public static func < (lhs: BgHealthSeverity, rhs: BgHealthSeverity) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct BgHealthAssessment: Equatable, Sendable {
    public let severity: BgHealthSeverity
    public let ramTier: IphoneRamTier
    public let recommendedP2pHz: Double
    public let shouldPauseMapBitmapCache: Bool
    public let advisoryTitleVi: String?
    public let advisoryActionVi: String?
    public let suggestedCatalogCode: WearEngineCatalogCode?

    public init(
        severity: BgHealthSeverity, ramTier: IphoneRamTier, recommendedP2pHz: Double,
        shouldPauseMapBitmapCache: Bool, advisoryTitleVi: String?, advisoryActionVi: String?,
        suggestedCatalogCode: WearEngineCatalogCode?
    ) {
        self.severity = severity; self.ramTier = ramTier; self.recommendedP2pHz = recommendedP2pHz
        self.shouldPauseMapBitmapCache = shouldPauseMapBitmapCache
        self.advisoryTitleVi = advisoryTitleVi; self.advisoryActionVi = advisoryActionVi
        self.suggestedCatalogCode = suggestedCatalogCode
    }
}

public protocol WearEngineSdkClientProtocol: AnyObject {
    var onReceivePeerMessage: ((Data) -> Void)? { get set }
    func pingPeer(completion: @escaping (Int) -> Void)
    func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void)
    func openHuaweiHealthForAppSwitch() -> Bool
}

public final class UnlinkedWearEngineSdkClient: WearEngineSdkClientProtocol {
    public var onReceivePeerMessage: ((Data) -> Void)?
    private let huaweiHealthSchemeURL = URL(string: "huaweihealth://")

    public init() {}

    public func pingPeer(completion: @escaping (Int) -> Void) {
        completion(WearEngineSdkErrorCode.sdkUnavailable.rawValue)
    }

    public func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void) {
        completion(WearEngineSdkErrorCode.sdkUnavailable.rawValue)
    }

    public func openHuaweiHealthForAppSwitch() -> Bool {
        #if canImport(UIKit)
        guard let url = huaweiHealthSchemeURL else { return false }
        if Thread.isMainThread {
            return MainActor.assumeIsolated {
                guard UIApplication.shared.canOpenURL(url) else { return false }
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
                return true
            }
        }
        DispatchQueue.main.async {
            if UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url, options: [:], completionHandler: nil)
            }
        }
        return true
        #else
        return false
        #endif
    }
}
