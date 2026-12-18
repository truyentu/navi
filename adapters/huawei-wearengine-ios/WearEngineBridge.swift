import Foundation

private struct PendingP2pSlot { let base64Utf8: Data; let isCriticalP0: Bool; let enqueuedAtMs: UInt64 }
private struct QueuedSdkDispatch { let payload: Data; let token: UInt64; let startedAtMs: UInt64; let startedAtMonoMs: UInt64 }
private struct CompletionPost { let drain: Bool; let successCb: (() -> Void)?; let failure: FailureSideEffects? }
private struct FailureSideEffects { let shouldOpenHuaweiHealth: Bool; let error: WearEngineBridgeError; let errorCallback: ((WearEngineBridgeError) -> Void)? }

public final class WearEngineBridge {
    public static let defaultForceUnlockMs: UInt64 = 1_500
    public static let defaultMaxBase64Chars: Int = 1_024
    public static let defaultMaxAppSwitchRetries: Int = 2

    public static func monotonicNowMs() -> UInt64 { DispatchTime.now().uptimeNanoseconds / 1_000_000 }

    private let lock = NSLock()
    private let sdkClient: WearEngineSdkClientProtocol
    private let forceUnlockMs: UInt64
    private let maxBase64Chars: Int
    private let maxAppSwitchRetries: Int
    private let nowMsProvider: () -> UInt64

    private var _state: WearEngineBridgeState = .idle
    private var _isTransferring = false
    private var _currentInFlightCount = 0
    private var _maxObservedInFlight = 0
    private var _appSwitchPromptCount = 0
    private var _stuckRecoveryCount = 0
    private var _droppedStaleCount = 0
    private var _lastError: WearEngineBridgeError?
    private var _onDecodedWatchBytes: ((Data) -> Void)?
    private var _onBridgeError: ((WearEngineBridgeError) -> Void)?
    private var _onSendSucceeded: (() -> Void)?
    private var inFlightStartedAtMs: UInt64?
    private var activeTransferToken: UInt64 = 0
    private var pendingSlot: PendingP2pSlot?
    private var queuedDispatch: QueuedSdkDispatch?
    private var isDispatchingToSdk = false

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
    public var onSendSucceeded: (() -> Void)? {
        get { withLock { _onSendSucceeded } }
        set { withLock { _onSendSucceeded = newValue } }
    }

    public init(
        sdkClient: WearEngineSdkClientProtocol = UnlinkedWearEngineSdkClient(),
        forceUnlockMs: UInt64 = defaultForceUnlockMs,
        maxBase64Chars: Int = defaultMaxBase64Chars,
        maxAppSwitchRetries: Int = defaultMaxAppSwitchRetries,
        nowMsProvider: @escaping () -> UInt64 = WearEngineBridge.monotonicNowMs
    ) {
        self.sdkClient = sdkClient
        self.forceUnlockMs = max(100, min(5_000, forceUnlockMs))
        self.maxBase64Chars = max(128, min(Self.defaultMaxBase64Chars, maxBase64Chars))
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
                if self._isTransferring { self.fenceAndClearInFlightLocked() }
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

        let (shouldDrain, outcome): (Bool, WearEngineSendOutcome) = withLock {
            if _isTransferring {
                if let existing = pendingSlot, existing.isCriticalP0 && !isCriticalP0 {
                    _droppedStaleCount += 1
                    return (false, .queuedLatestOnly(replacedPrevious: false))
                }
                let replaced = (pendingSlot != nil)
                if replaced { _droppedStaleCount += 1 }
                pendingSlot = PendingP2pSlot(base64Utf8: payload, isCriticalP0: isCriticalP0, enqueuedAtMs: nowMs)
                return (false, .queuedLatestOnly(replacedPrevious: replaced))
            }
            let token = reserveInFlightLocked(startedAtMs: nowMs)
            queuedDispatch = QueuedSdkDispatch(payload: payload, token: token, startedAtMs: nowMs, startedAtMonoMs: nowMsProvider())
            return (true, .dispatched(base64Chars: payload.count))
        }
        if shouldDrain { drainSdkDispatchIfNeeded() }
        return outcome
    }

    @discardableResult
    public func evaluateWatchdog(nowMs: UInt64) -> WearEngineBridgeError? {
        let hit: (WearEngineBridgeError, ((WearEngineBridgeError) -> Void)?)? = withLock {
            guard _isTransferring, let started = inFlightStartedAtMs,
                  nowMs >= started, (nowMs - started) >= forceUnlockMs else { return nil }
            let stalled = nowMs - started
            fenceAndClearInFlightLocked()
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
            fenceAndClearInFlightLocked()
            _state = .ready
            _lastError = nil
        }
        ping(nowMs: nowMs)
    }

    private func fenceAndClearInFlightLocked() {
        activeTransferToken &+= 1; _isTransferring = false; _currentInFlightCount = 0
        inFlightStartedAtMs = nil; pendingSlot = nil; queuedDispatch = nil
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

    // Serialized trampoline prevents pre-dispatch races & sync-completion deadlocks without holding lock across SDK calls.
    private func drainSdkDispatchIfNeeded() {
        var firstPass = true
        while true {
            let job = withLock { () -> QueuedSdkDispatch? in
                if !firstPass { isDispatchingToSdk = false }
                guard !isDispatchingToSdk, let next = queuedDispatch else { return nil }
                queuedDispatch = nil
                guard next.token == activeTransferToken, _isTransferring else { return nil }
                isDispatchingToSdk = true
                return next
            }
            firstPass = false
            guard let job else { return }
            sdkClient.sendP2pMessage(job.payload) { [weak self] code in
                self?.handleSendCompletion(token: job.token, code: code, startedAtMs: job.startedAtMs, startedAtMonoMs: job.startedAtMonoMs)
            }
        }
    }

    private func handleSendCompletion(token: UInt64, code: Int, startedAtMs: UInt64, startedAtMonoMs: UInt64) {
        let post = withLock { () -> CompletionPost in
            guard token == activeTransferToken else { return CompletionPost(drain: false, successCb: nil, failure: nil) }
            _isTransferring = false
            _currentInFlightCount = 0
            inFlightStartedAtMs = nil
            if Self.isSuccessCode(code) {
                _state = .ready
                _appSwitchPromptCount = 0
                _lastError = nil
                let okCb = _onSendSucceeded
                if let next = pendingSlot {
                    pendingSlot = nil
                    let monoNow = nowMsProvider()
                    let elapsed = monoNow >= startedAtMonoMs ? (monoNow - startedAtMonoMs) : 0
                    let (sum, ovf) = startedAtMs.addingReportingOverflow(elapsed)
                    let nextStart = max(ovf ? UInt64.max : sum, next.enqueuedAtMs)
                    let nextToken = reserveInFlightLocked(startedAtMs: nextStart)
                    queuedDispatch = QueuedSdkDispatch(payload: next.base64Utf8, token: nextToken, startedAtMs: nextStart, startedAtMonoMs: monoNow)
                    return CompletionPost(drain: true, successCb: okCb, failure: nil)
                }
                return CompletionPost(drain: false, successCb: okCb, failure: nil)
            }
            pendingSlot = nil
            queuedDispatch = nil
            return CompletionPost(drain: false, successCb: nil, failure: applySdkFailureLocked(code))
        }
        post.successCb?()
        if post.drain {
            drainSdkDispatchIfNeeded()
        } else if let effects = post.failure {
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
