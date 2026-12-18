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
        guard let url = huaweiHealthSchemeURL, Thread.isMainThread else { return false }
        return MainActor.assumeIsolated {
            guard UIApplication.shared.canOpenURL(url) else { return false }
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            return true
        }
        #else
        return false
        #endif
    }
}

private struct PendingP2pSlot {
    let base64Utf8: Data
    let isCriticalP0: Bool
}

public final class WearEngineBridge {
    public static let defaultForceUnlockMs: UInt64 = 2_000
    public static let defaultMaxBase64Chars: Int = 1_024
    public static let defaultMaxAppSwitchRetries: Int = 2

    public private(set) var state: WearEngineBridgeState = .idle
    public private(set) var isTransferring: Bool = false
    public private(set) var currentInFlightCount: Int = 0
    public private(set) var maxObservedInFlight: Int = 0
    public private(set) var appSwitchPromptCount: Int = 0
    public private(set) var stuckRecoveryCount: Int = 0
    public private(set) var droppedStaleCount: Int = 0
    public private(set) var lastError: WearEngineBridgeError?

    public var onDecodedWatchBytes: ((Data) -> Void)?
    public var onBridgeError: ((WearEngineBridgeError) -> Void)?

    private let sdkClient: WearEngineSdkClientProtocol
    private let forceUnlockMs: UInt64
    private let maxBase64Chars: Int
    private let maxAppSwitchRetries: Int
    private var inFlightStartedAtMs: UInt64?
    private var activeTransferToken: UInt64 = 0
    private var pendingSlot: PendingP2pSlot?

    public init(
        sdkClient: WearEngineSdkClientProtocol = UnlinkedWearEngineSdkClient(),
        forceUnlockMs: UInt64 = defaultForceUnlockMs,
        maxBase64Chars: Int = defaultMaxBase64Chars,
        maxAppSwitchRetries: Int = defaultMaxAppSwitchRetries
    ) {
        self.sdkClient = sdkClient
        self.forceUnlockMs = max(100, min(5_000, forceUnlockMs))
        self.maxBase64Chars = max(128, min(4_096, maxBase64Chars))
        self.maxAppSwitchRetries = max(0, maxAppSwitchRetries)
        self.sdkClient.onReceivePeerMessage = { [weak self] incoming in
            self?.handleIncomingPeerPayload(incoming)
        }
    }

    public func validateTransferMode(_ mode: WearEngineTransferMode) throws {
        guard mode == .p2pMessageBase64 else {
            let err = WearEngineBridgeError.fileTransferForbidden
            emitError(err)
            throw err
        }
    }

    public func ping(nowMs: UInt64) {
        sdkClient.pingPeer { [weak self] code in
            guard let self else { return }
            if code == WearEngineSdkErrorCode.success.rawValue || code == WearEngineSdkErrorCode.messageSendSuccess.rawValue {
                self.state = self.isTransferring ? .transferring : .ready
                self.appSwitchPromptCount = 0
                self.lastError = nil
            } else {
                self.handleSdkFailureCode(code)
            }
        }
    }

    @discardableResult
    public func sendUwpFrame(
        _ rawUwpBytes: Data,
        isCriticalP0: Bool = false,
        mode: WearEngineTransferMode = .p2pMessageBase64,
        nowMs: UInt64
    ) throws -> WearEngineSendOutcome {
        try validateTransferMode(mode)
        guard !rawUwpBytes.isEmpty else {
            let err = WearEngineBridgeError.emptyPayload
            emitError(err)
            throw err
        }
        let b64String = rawUwpBytes.base64EncodedString()
        guard b64String.utf8.count <= maxBase64Chars else {
            let err = WearEngineBridgeError.payloadTooLarge(base64Chars: b64String.utf8.count, limit: maxBase64Chars)
            emitError(err)
            throw err
        }
        let payload = Data(b64String.utf8)

        if isTransferring {
            if let existing = pendingSlot, existing.isCriticalP0 && !isCriticalP0 {
                droppedStaleCount += 1
                return .queuedLatestOnly(replacedPrevious: false)
            }
            let replaced = (pendingSlot != nil)
            if replaced { droppedStaleCount += 1 }
            pendingSlot = PendingP2pSlot(base64Utf8: payload, isCriticalP0: isCriticalP0)
            return .queuedLatestOnly(replacedPrevious: replaced)
        }
        dispatchImmediate(payload, nowMs: nowMs)
        return .dispatched(base64Chars: payload.count)
    }

    @discardableResult
    public func evaluateWatchdog(nowMs: UInt64) -> WearEngineBridgeError? {
        guard isTransferring, let started = inFlightStartedAtMs else { return nil }
        guard nowMs >= started, (nowMs - started) >= forceUnlockMs else { return nil }
        let stalled = nowMs - started
        activeTransferToken &+= 1
        isTransferring = false
        currentInFlightCount = 0
        inFlightStartedAtMs = nil
        pendingSlot = nil
        state = .updatingStuck
        stuckRecoveryCount += 1
        let err = WearEngineBridgeError.updatingStuck(stalledMs: stalled)
        emitError(err)
        return err
    }

    public func resetStuckSession(nowMs: UInt64) {
        activeTransferToken &+= 1
        isTransferring = false
        currentInFlightCount = 0
        inFlightStartedAtMs = nil
        pendingSlot = nil
        state = .ready
        lastError = nil
        ping(nowMs: nowMs)
    }

    private func dispatchImmediate(_ base64Utf8: Data, nowMs: UInt64) {
        activeTransferToken &+= 1
        let token = activeTransferToken
        isTransferring = true
        currentInFlightCount = 1
        maxObservedInFlight = max(maxObservedInFlight, currentInFlightCount)
        inFlightStartedAtMs = nowMs
        state = .transferring

        sdkClient.sendP2pMessage(base64Utf8) { [weak self] code in
            guard let self, token == self.activeTransferToken else { return }
            self.isTransferring = false
            self.currentInFlightCount = 0
            self.inFlightStartedAtMs = nil
            let ok = (code == WearEngineSdkErrorCode.success.rawValue || code == WearEngineSdkErrorCode.messageSendSuccess.rawValue)
            if ok {
                self.state = .ready
                self.appSwitchPromptCount = 0
                self.lastError = nil
                if let next = self.pendingSlot {
                    self.pendingSlot = nil
                    self.dispatchImmediate(next.base64Utf8, nowMs: nowMs)
                }
            } else {
                self.pendingSlot = nil
                self.handleSdkFailureCode(code)
            }
        }
    }

    private func handleSdkFailureCode(_ code: Int) {
        if code == WearEngineSdkErrorCode.appSwitchRequired.rawValue {
            state = .awaitingAppSwitchRecovery
            if appSwitchPromptCount < maxAppSwitchRetries {
                appSwitchPromptCount += 1
                _ = sdkClient.openHuaweiHealthForAppSwitch()
                emitError(.appSwitchRequired(code: code))
            } else {
                emitError(.appSwitchRetryBudgetExhausted)
            }
            return
        }
        if code == 30 || code == 40 || code == 47 {
            state = .updatingStuck
            stuckRecoveryCount += 1
            emitError(.updatingStuck(stalledMs: 0))
            return
        }
        state = .idle
        emitError(.sdkError(code: code))
    }

    private func handleIncomingPeerPayload(_ incoming: Data) {
        guard !incoming.isEmpty else { return }
        if incoming.first == 0xA1 { onDecodedWatchBytes?(incoming); return }
        if let str = String(data: incoming, encoding: .utf8),
           let decoded = Data(base64Encoded: str.trimmingCharacters(in: .whitespacesAndNewlines)),
           !decoded.isEmpty {
            onDecodedWatchBytes?(decoded)
        }
    }

    private func emitError(_ error: WearEngineBridgeError) {
        lastError = error
        onBridgeError?(error)
    }
}
