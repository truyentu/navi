import Foundation

private struct PendingP2pSlot {
    let base64Utf8: Data
    let isCriticalP0: Bool
    let enqueuedAtMs: UInt64
}

private struct FailureSideEffects {
    let shouldOpenHuaweiHealth: Bool
    let error: WearEngineBridgeError
    let errorCallback: ((WearEngineBridgeError) -> Void)?
}

public final class WearEngineBridge {
    public static let defaultForceUnlockMs: UInt64 = 2_000
    public static let defaultMaxBase64Chars: Int = 1_024
    public static let defaultMaxAppSwitchRetries: Int = 2

    private let lock = NSLock()
    private let sdkClient: WearEngineSdkClientProtocol
    private let forceUnlockMs: UInt64
    private let maxBase64Chars: Int
    private let maxAppSwitchRetries: Int
    private let nowMsProvider: (() -> UInt64)?

    private var _state: WearEngineBridgeState = .idle
    private var _isTransferring: Bool = false
    private var _currentInFlightCount: Int = 0
    private var _maxObservedInFlight: Int = 0
    private var _appSwitchPromptCount: Int = 0
    private var _stuckRecoveryCount: Int = 0
    private var _droppedStaleCount: Int = 0
    private var _lastError: WearEngineBridgeError?
    private var _onDecodedWatchBytes: ((Data) -> Void)?
    private var _onBridgeError: ((WearEngineBridgeError) -> Void)?
    private var inFlightStartedAtMs: UInt64?
    private var activeTransferToken: UInt64 = 0
    private var pendingSlot: PendingP2pSlot?

    private func withLock<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }

    public var state: WearEngineBridgeState { withLock { _state } }
    public var isTransferring: Bool { withLock { _isTransferring } }
    public var currentInFlightCount: Int { withLock { _currentInFlightCount } }
    public var maxObservedInFlight: Int { withLock { _maxObservedInFlight } }
    public var appSwitchPromptCount: Int { withLock { _appSwitchPromptCount } }
    public var stuckRecoveryCount: Int { withLock { _stuckRecoveryCount } }
    public var droppedStaleCount: Int { withLock { _droppedStaleCount } }
    public var lastError: WearEngineBridgeError? { withLock { _lastError } }
    public var onDecodedWatchBytes: ((Data) -> Void)? {
        get { withLock { _onDecodedWatchBytes } }
        set { withLock { _onDecodedWatchBytes = newValue } }
    }
    public var onBridgeError: ((WearEngineBridgeError) -> Void)? {
        get { withLock { _onBridgeError } }
        set { withLock { _onBridgeError = newValue } }
    }

    public init(
        sdkClient: WearEngineSdkClientProtocol = UnlinkedWearEngineSdkClient(),
        forceUnlockMs: UInt64 = defaultForceUnlockMs,
        maxBase64Chars: Int = defaultMaxBase64Chars,
        maxAppSwitchRetries: Int = defaultMaxAppSwitchRetries,
        nowMsProvider: (() -> UInt64)? = nil
    ) {
        self.sdkClient = sdkClient
        self.forceUnlockMs = max(100, min(5_000, forceUnlockMs))
        self.maxBase64Chars = max(128, min(4_096, maxBase64Chars))
        self.maxAppSwitchRetries = max(0, maxAppSwitchRetries)
        self.nowMsProvider = nowMsProvider
        self.sdkClient.onReceivePeerMessage = { [weak self] incoming in
            self?.handleIncomingPeerPayload(incoming)
        }
    }

    public func validateTransferMode(_ mode: WearEngineTransferMode) throws {
        guard mode == .p2pMessageBase64 else {
            let err = WearEngineBridgeError.fileTransferForbidden
            emitErrorUnlocked(err)
            throw err
        }
    }

    public func ping(nowMs: UInt64) {
        sdkClient.pingPeer { [weak self] code in
            guard let self else { return }
            let effects: FailureSideEffects? = self.withLock {
                if Self.isSuccessCode(code) {
                    self._state = self._isTransferring ? .transferring : .ready
                    self._appSwitchPromptCount = 0
                    self._lastError = nil
                    return nil
                }
                // Fence & unlock any wedged in-flight transfer so state and isTransferring never diverge
                if self._isTransferring {
                    self.activeTransferToken &+= 1
                    self._isTransferring = false
                    self._currentInFlightCount = 0
                    self.inFlightStartedAtMs = nil
                    self.pendingSlot = nil
                }
                return self.applySdkFailureLocked(code)
            }
            if let effects { self.runFailureSideEffectsUnlocked(effects) }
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
            emitErrorUnlocked(err)
            throw err
        }
        let b64String = rawUwpBytes.base64EncodedString()
        guard b64String.utf8.count <= maxBase64Chars else {
            let err = WearEngineBridgeError.payloadTooLarge(base64Chars: b64String.utf8.count, limit: maxBase64Chars)
            emitErrorUnlocked(err)
            throw err
        }
        let payload = Data(b64String.utf8)

        let (dispatchToken, outcome): (UInt64?, WearEngineSendOutcome) = withLock {
            if _isTransferring {
                if let existing = pendingSlot, existing.isCriticalP0 && !isCriticalP0 {
                    _droppedStaleCount += 1
                    return (nil, .queuedLatestOnly(replacedPrevious: false))
                }
                let replaced = (pendingSlot != nil)
                if replaced { _droppedStaleCount += 1 }
                pendingSlot = PendingP2pSlot(base64Utf8: payload, isCriticalP0: isCriticalP0, enqueuedAtMs: nowMs)
                return (nil, .queuedLatestOnly(replacedPrevious: replaced))
            }
            return (reserveInFlightLocked(startedAtMs: nowMs), .dispatched(base64Chars: payload.count))
        }
        if let token = dispatchToken {
            invokeSdkSendUnlocked(payload, token: token, startedAtMs: nowMs)
        }
        return outcome
    }

    @discardableResult
    public func evaluateWatchdog(nowMs: UInt64) -> WearEngineBridgeError? {
        let hit: (WearEngineBridgeError, ((WearEngineBridgeError) -> Void)?)? = withLock {
            guard _isTransferring, let started = inFlightStartedAtMs,
                  nowMs >= started, (nowMs - started) >= forceUnlockMs else { return nil }
            let stalled = nowMs - started
            activeTransferToken &+= 1
            _isTransferring = false
            _currentInFlightCount = 0
            inFlightStartedAtMs = nil
            pendingSlot = nil
            _state = .updatingStuck
            _stuckRecoveryCount += 1
            let err = WearEngineBridgeError.updatingStuck(stalledMs: stalled)
            _lastError = err
            return (err, _onBridgeError)
        }
        guard let (err, cb) = hit else { return nil }
        cb?(err)
        return err
    }

    public func resetStuckSession(nowMs: UInt64) {
        withLock {
            activeTransferToken &+= 1
            _isTransferring = false
            _currentInFlightCount = 0
            inFlightStartedAtMs = nil
            pendingSlot = nil
            _state = .ready
            _lastError = nil
        }
        ping(nowMs: nowMs)
    }

    private func reserveInFlightLocked(startedAtMs: UInt64) -> UInt64 {
        activeTransferToken &+= 1
        _isTransferring = true
        _currentInFlightCount = 1
        _maxObservedInFlight = max(_maxObservedInFlight, _currentInFlightCount)
        inFlightStartedAtMs = startedAtMs
        _state = .transferring
        return activeTransferToken
    }

    private func invokeSdkSendUnlocked(_ base64Utf8: Data, token: UInt64, startedAtMs: UInt64) {
        sdkClient.sendP2pMessage(base64Utf8) { [weak self] code in
            self?.handleSendCompletion(token: token, code: code, startedAtMs: startedAtMs)
        }
    }

    private func handleSendCompletion(token: UInt64, code: Int, startedAtMs: UInt64) {
        let postAction: (next: (Data, UInt64, UInt64)?, failure: FailureSideEffects?) = withLock {
            guard token == activeTransferToken else { return (nil, nil) }
            _isTransferring = false
            _currentInFlightCount = 0
            inFlightStartedAtMs = nil
            if Self.isSuccessCode(code) {
                _state = .ready
                _appSwitchPromptCount = 0
                _lastError = nil
                if let next = pendingSlot {
                    pendingSlot = nil
                    let nextStart = max(nowMsProvider?() ?? 0, max(startedAtMs, next.enqueuedAtMs))
                    let nextToken = reserveInFlightLocked(startedAtMs: nextStart)
                    return ((next.base64Utf8, nextToken, nextStart), nil)
                }
                return (nil, nil)
            }
            pendingSlot = nil
            return (nil, applySdkFailureLocked(code))
        }
        if let (payload, nextToken, nextStart) = postAction.next {
            invokeSdkSendUnlocked(payload, token: nextToken, startedAtMs: nextStart)
        } else if let effects = postAction.failure {
            runFailureSideEffectsUnlocked(effects)
        }
    }

    private func applySdkFailureLocked(_ code: Int) -> FailureSideEffects {
        if code == WearEngineSdkErrorCode.appSwitchRequired.rawValue {
            _state = .awaitingAppSwitchRecovery
            if _appSwitchPromptCount < maxAppSwitchRetries {
                _appSwitchPromptCount += 1
                let err = WearEngineBridgeError.appSwitchRequired(code: code)
                _lastError = err
                return FailureSideEffects(shouldOpenHuaweiHealth: true, error: err, errorCallback: _onBridgeError)
            }
            let err = WearEngineBridgeError.appSwitchRetryBudgetExhausted
            _lastError = err
            return FailureSideEffects(shouldOpenHuaweiHealth: false, error: err, errorCallback: _onBridgeError)
        }
        if code == 30 || code == 40 || code == 47 {
            _state = .updatingStuck
            _stuckRecoveryCount += 1
            let err = WearEngineBridgeError.updatingStuck(stalledMs: 0)
            _lastError = err
            return FailureSideEffects(shouldOpenHuaweiHealth: false, error: err, errorCallback: _onBridgeError)
        }
        _state = .idle
        let err = WearEngineBridgeError.sdkError(code: code)
        _lastError = err
        return FailureSideEffects(shouldOpenHuaweiHealth: false, error: err, errorCallback: _onBridgeError)
    }

    private func runFailureSideEffectsUnlocked(_ effects: FailureSideEffects) {
        if effects.shouldOpenHuaweiHealth { _ = sdkClient.openHuaweiHealthForAppSwitch() }
        effects.errorCallback?(effects.error)
    }

    private func handleIncomingPeerPayload(_ incoming: Data) {
        guard !incoming.isEmpty else { return }
        let cb = withLock { _onDecodedWatchBytes }
        if incoming.first == 0xA1 { cb?(incoming); return }
        if let str = String(data: incoming, encoding: .utf8),
           let decoded = Data(base64Encoded: str.trimmingCharacters(in: .whitespacesAndNewlines)),
           !decoded.isEmpty {
            cb?(decoded)
        }
    }

    private func emitErrorUnlocked(_ error: WearEngineBridgeError) {
        let cb: ((WearEngineBridgeError) -> Void)? = withLock { _lastError = error; return _onBridgeError }
        cb?(error)
    }

    private static func isSuccessCode(_ code: Int) -> Bool {
        code == WearEngineSdkErrorCode.success.rawValue || code == WearEngineSdkErrorCode.messageSendSuccess.rawValue
    }
}
