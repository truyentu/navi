import Foundation

public final class BleV2Transport {
    public static func monotonicNowMs() -> UInt64 {
        DispatchTime.now().uptimeNanoseconds / 1_000_000
    }

    // Strict lock acquisition order: txWriteLock -> capacityCondition -> lock (never reversed).
    let txWriteLock = NSLock()
    let capacityCondition = NSCondition()
    let lock = NSLock()
    let core: BleV2CoreDelegate
    let central: BleCentralClientProtocol
    let configuredChunkBytes: Int
    let maxPendingChunks: Int
    let nowMsProvider: () -> UInt64

    var _state: BleV2ConnectionState = .disconnected
    var _connectingPeripheralId: UUID?
    var _activePeripheralId: UUID?
    var _matchedCandidateIndex: UInt32?
    var _lastWatchActivityMs: UInt64 = 0
    var _yieldCount = 0
    var _sentChunkCount = 0
    var _pendingChunkCount = 0
    var _writeReadyEpoch: UInt64 = 0
    var _isTxWriteActive = false, _deferredCapacityNotify = false
    var _deferredWriteError: Error?
    var _lastWriteError: Error?
    var _onDecryptedUwpFrame: ((Data) -> Void)?
    var _onHandshakeNotify005F: ((Data) -> Void)?
    var _onPeripheralDiscovered: ((UUID, String?, Int) -> Void)?
    var _onReadyForHandshake: ((UUID) -> Void)?
    var _onWriteCapacityAvailable: (() -> Void)?
    var _onWriteError: ((Error) -> Void)?

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }; return try body()
    }

    public var state: BleV2ConnectionState { withLock { _state } }
    public var connectingPeripheralId: UUID? { withLock { _connectingPeripheralId } }
    public var activePeripheralId: UUID? { withLock { _activePeripheralId } }
    public var matchedCandidateIndex: UInt32? { withLock { _matchedCandidateIndex } }
    public var lastWatchActivityMs: UInt64 { withLock { _lastWatchActivityMs } }
    public var yieldCount: Int { withLock { _yieldCount } }
    public var sentChunkCount: Int { withLock { _sentChunkCount } }
    public var pendingChunkCount: Int { withLock { _pendingChunkCount } }

    public var onDecryptedUwpFrame: ((Data) -> Void)? {
        get { withLock { _onDecryptedUwpFrame } }
        set { withLock { _onDecryptedUwpFrame = newValue } }
    }
    public var onHandshakeNotify005F: ((Data) -> Void)? {
        get { withLock { _onHandshakeNotify005F } }
        set { withLock { _onHandshakeNotify005F = newValue } }
    }
    public var onPeripheralDiscovered: ((UUID, String?, Int) -> Void)? {
        get { withLock { _onPeripheralDiscovered } }
        set { withLock { _onPeripheralDiscovered = newValue } }
    }
    public var onReadyForHandshake: ((UUID) -> Void)? {
        get { withLock { _onReadyForHandshake } }
        set { withLock { _onReadyForHandshake = newValue } }
    }
    public var onWriteCapacityAvailable: (() -> Void)? {
        get { withLock { _onWriteCapacityAvailable } }
        set { withLock { _onWriteCapacityAvailable = newValue } }
    }

    public init(
        core: BleV2CoreDelegate,
        central: BleCentralClientProtocol,
        chunkBytes: Int = BleV2Constants.defaultChunkBytes,
        maxPendingChunks: Int = BleV2Constants.maxPendingChunks,
        nowMsProvider: @escaping () -> UInt64 = BleV2Transport.monotonicNowMs
    ) {
        self.core = core
        self.central = central
        self.configuredChunkBytes = max(20, min(512, chunkBytes))
        self.maxPendingChunks = max(1, maxPendingChunks)
        self.nowMsProvider = nowMsProvider

        self.central.onDidDiscoverPeripheral = { [weak self] pid, name, rssi in
            guard let self else { return }
            let cb = self.withLock { self._onPeripheralDiscovered }
            cb?(pid, name, rssi)
        }
        self.central.onDidReceiveNotify005F = { [weak self] data in
            guard let self else { return }
            _ = try? self.handleIncomingNotify005F(data, nowMs: self.nowMsProvider())
        }
        self.central.onDidCompleteWrite005E = { [weak self] count, error in
            self?.handleWriteCompleted(count: count, error: error)
        }
        self.central.onReadyToWrite005E = { [weak self] in
            self?.notifyWriteCapacityUnlocked()
        }
        self.central.onDidDisconnect = { [weak self] pid, _ in
            guard let self else { return }
            let matched = self.withLock { () -> Bool in
                guard self._activePeripheralId == pid || self._connectingPeripheralId == pid else { return false }
                if self._state != .yieldedToCompanion { self._state = .disconnected }
                self._connectingPeripheralId = nil
                self._activePeripheralId = nil
                self._matchedCandidateIndex = nil
                self._pendingChunkCount = 0
                self._lastWriteError = nil
                return true
            }
            if matched { self.broadcastCapacityCondition() }
        }
        self.central.onDidRestorePeripherals = { [weak self] ids in
            guard let self else { return }
            self.restoreConnectedPeripherals(ids, nowMs: self.nowMsProvider())
        }
        self.central.onDidBecomeReady = { [weak self] pid in
            guard let self else { return }
            self.handlePeripheralReady(pid, nowMs: self.nowMsProvider())
        }
    }

    public func restoreConnectedPeripherals(_ peripheralIds: [UUID], nowMs: UInt64) {
        withLock {
            guard let first = peripheralIds.first else { return }
            _connectingPeripheralId = nil
            _activePeripheralId = first
            _matchedCandidateIndex = nil
            _state = .connected
            _lastWatchActivityMs = nowMs
            _pendingChunkCount = 0
            _lastWriteError = nil
        }
    }

    public func connect(peripheralId: UUID, nowMs: UInt64) throws {
        withLock {
            _state = .connecting
            _connectingPeripheralId = peripheralId
            _activePeripheralId = nil
            _matchedCandidateIndex = nil
            _pendingChunkCount = 0
            _lastWriteError = nil
        }
        do {
            try central.connect(peripheralId: peripheralId)
        } catch let adapterErr as BleV2AdapterError {
            withLock {
                if _connectingPeripheralId == peripheralId {
                    _connectingPeripheralId = nil; _activePeripheralId = nil; _state = .disconnected
                }
            }
            throw adapterErr
        } catch {
            withLock {
                if _connectingPeripheralId == peripheralId {
                    _connectingPeripheralId = nil; _activePeripheralId = nil; _state = .disconnected
                }
            }
            throw BleV2AdapterError.sessionHeldByCompanion
        }
        try withLock {
            if central.isConnectionAsync {
                if _activePeripheralId == peripheralId,
                   _state == .connected || _state == .step1Sent || _state == .step2Verified || _state == .authenticated {
                    _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
                    return
                }
                guard _state == .connecting && _connectingPeripheralId == peripheralId else {
                    throw BleV2AdapterError.sessionHeldByCompanion
                }
                return
            }
            guard _state == .connecting || (_state == .connected && _activePeripheralId == peripheralId) else {
                throw BleV2AdapterError.sessionHeldByCompanion
            }
            _connectingPeripheralId = nil
            _activePeripheralId = peripheralId
            _state = .connected
            _lastWatchActivityMs = nowMs
            _pendingChunkCount = 0
            _lastWriteError = nil
        }
    }

    public func startHandshake(phoneNonce16: Data, nowMs: UInt64) throws -> Data {
        try withTxWriteLock {
            let maxWriteLen = central.maxWriteValueLength
            let (pid, step1, chunks): (UUID, Data, [Data]) = try withLock {
                guard let pid = _activePeripheralId,
                      _state != .disconnected, _state != .connecting,
                      _state != .linkLost, _state != .yieldedToCompanion else {
                    throw BleV2AdapterError.notConnected
                }
                guard phoneNonce16.count == 16 else { throw BleV2AdapterError.invalidNonceLength }
                let payload = try core.bleV2StartAuth(phoneNonce16: phoneNonce16)
                return (pid, payload, try reserveChunksLocked(for: payload, maxWriteLength: maxWriteLen))
            }
            try writeReservedChunksUnderTxLock(chunks, deadlineMonoMs: 0, requireAuthenticated: false)
            return try withLock {
                guard _activePeripheralId == pid,
                      _state != .disconnected, _state != .connecting,
                      _state != .linkLost, _state != .yieldedToCompanion else {
                    throw BleV2AdapterError.notConnected
                }
                _state = .step1Sent
                _lastWatchActivityMs = nowMs
                return step1
            }
        }
    }

    public func handleStep2Challenge(
        phoneNonce16: Data, watchNonce16: Data, watchHmac32: Data, candidateKeys: [Data], nowMs: UInt64
    ) throws -> BleV2Step2Outcome {
        try withLock {
            guard _state == .step1Sent else { throw BleV2AdapterError.notConnected }
            guard phoneNonce16.count == 16, watchNonce16.count == 16 else { throw BleV2AdapterError.invalidNonceLength }
            guard watchHmac32.count == 32 else { throw BleV2AdapterError.invalidHmacLength }
            guard !candidateKeys.isEmpty else { throw BleV2AdapterError.authKeyRejected }
            let outcome = try core.bleV2VerifyStep2Candidates(
                phoneNonce16: phoneNonce16, watchNonce16: watchNonce16,
                watchHmac32: watchHmac32, candidateKeys: candidateKeys
            )
            guard outcome.matched else { throw BleV2AdapterError.authKeyRejected }
            _matchedCandidateIndex = outcome.matchedCandidateIdx
            _state = .step2Verified
            _lastWatchActivityMs = nowMs
            return outcome
        }
    }

    public func sendStep3Capabilities(
        leastPrivilegeCapability: UInt32 = BleV2Constants.defaultLeastPrivilegeCapability,
        phoneName: String,
        nowMs: UInt64
    ) throws -> Data {
        try withTxWriteLock {
            let maxWriteLen = central.maxWriteValueLength
            let (pid, step3, chunks): (UUID, Data, [Data]) = try withLock {
                guard let pid = _activePeripheralId, _state == .step2Verified else { throw BleV2AdapterError.notAuthenticated }
                guard leastPrivilegeCapability != 0, ~leastPrivilegeCapability != 0 else {
                    throw BleV2AdapterError.invalidCapabilityMask
                }
                let trimmed = phoneName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { throw BleV2AdapterError.emptyPhoneName }
                let payload = try core.bleV2BuildStep3(leastPrivilegeCapability: leastPrivilegeCapability, phoneName: trimmed)
                return (pid, payload, try reserveChunksLocked(for: payload, maxWriteLength: maxWriteLen))
            }
            try writeReservedChunksUnderTxLock(chunks, deadlineMonoMs: 0, requireAuthenticated: false)
            return try withLock {
                guard _activePeripheralId == pid, _state == .step2Verified else {
                    throw BleV2AdapterError.notAuthenticated
                }
                _state = .authenticated
                _lastWatchActivityMs = nowMs
                return step3
            }
        }
    }

    @discardableResult
    public func evaluateAutoYield(nowMs: UInt64) -> Bool {
        let yieldTarget: UUID? = withLock {
            guard let pid = _activePeripheralId, _state != .yieldedToCompanion,
                  core.bleV2ShouldYieldIdle(nowMs: nowMs) else { return nil }
            _connectingPeripheralId = nil; _activePeripheralId = nil; _matchedCandidateIndex = nil
            _pendingChunkCount = 0; _lastWriteError = nil; _state = .yieldedToCompanion; _yieldCount += 1
            return pid
        }
        guard let pid = yieldTarget else { return false }
        broadcastCapacityCondition()
        central.cancelPeripheralConnection(peripheralId: pid)
        return true
    }

    public func yieldConnectionNow() {
        let yieldTarget: UUID? = withLock {
            guard let pid = _activePeripheralId ?? _connectingPeripheralId else { return nil }
            _connectingPeripheralId = nil; _activePeripheralId = nil; _matchedCandidateIndex = nil
            _pendingChunkCount = 0; _lastWriteError = nil; _state = .yieldedToCompanion; _yieldCount += 1
            return pid
        }
        broadcastCapacityCondition()
        if let pid = yieldTarget { central.cancelPeripheralConnection(peripheralId: pid) }
    }

    public func checkLinkWatchdog(nowMs: UInt64) throws {
        var didLose = false
        defer { if didLose { broadcastCapacityCondition() } }
        try withLock {
            guard _state == .authenticated, _activePeripheralId != nil else { return }
            if nowMs >= _lastWatchActivityMs && (nowMs - _lastWatchActivityMs) > BleV2Constants.linkLossTimeoutMs {
                _state = .linkLost; didLose = true
                throw BleV2AdapterError.linkLost
            }
        }
    }
}
