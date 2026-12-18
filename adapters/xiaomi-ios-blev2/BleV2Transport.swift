import Foundation

public final class BleV2Transport {
    private let lock = NSLock()
    private let core: BleV2CoreDelegate
    private let central: BleCentralClientProtocol
    private let configuredChunkBytes: Int
    private let maxPendingChunks: Int
    private let nowMsProvider: () -> UInt64

    private var _state: BleV2ConnectionState = .disconnected
    private var _activePeripheralId: UUID?
    private var _matchedCandidateIndex: UInt32?
    private var _lastWatchActivityMs: UInt64 = 0
    private var _yieldCount: Int = 0
    private var _sentChunkCount: Int = 0
    private var _pendingChunkCount: Int = 0
    private var _onDecryptedUwpFrame: ((Data) -> Void)?

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }; return try body()
    }

    public var state: BleV2ConnectionState { withLock { _state } }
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

    public init(
        core: BleV2CoreDelegate,
        central: BleCentralClientProtocol,
        chunkBytes: Int = BleV2Constants.defaultChunkBytes,
        maxPendingChunks: Int = BleV2Constants.maxPendingChunks,
        nowMsProvider: @escaping () -> UInt64 = { UInt64(Date().timeIntervalSince1970 * 1_000) }
    ) {
        self.core = core
        self.central = central
        self.configuredChunkBytes = max(20, min(512, chunkBytes))
        self.maxPendingChunks = max(1, maxPendingChunks)
        self.nowMsProvider = nowMsProvider

        self.central.onDidReceiveNotify005F = { [weak self] data in
            guard let self else { return }
            _ = try? self.handleIncomingNotify005F(data, nowMs: self.nowMsProvider())
        }
        self.central.onDidRestorePeripherals = { [weak self] ids in
            guard let self else { return }
            self.restoreConnectedPeripherals(ids, nowMs: self.nowMsProvider())
        }
        self.central.onDidDisconnect = { [weak self] pid, _ in
            guard let self else { return }
            self.withLock {
                guard self._activePeripheralId == pid else { return }
                if self._state != .yieldedToCompanion { self._state = .disconnected }
                self._activePeripheralId = nil
                self._matchedCandidateIndex = nil
                self._pendingChunkCount = 0
            }
        }
    }

    public func restoreConnectedPeripherals(_ peripheralIds: [UUID], nowMs: UInt64) {
        withLock {
            guard let first = peripheralIds.first else { return }
            _activePeripheralId = first
            _matchedCandidateIndex = nil
            _state = .connected
            _lastWatchActivityMs = nowMs
            _pendingChunkCount = 0
        }
    }

    public func connect(peripheralId: UUID, nowMs: UInt64) throws {
        withLock {
            _state = .connecting
            _activePeripheralId = nil
            _matchedCandidateIndex = nil
            _pendingChunkCount = 0
        }
        do {
            try central.connect(peripheralId: peripheralId)
        } catch let adapterErr as BleV2AdapterError {
            withLock { _state = .disconnected; _activePeripheralId = nil }
            throw adapterErr
        } catch {
            withLock { _state = .disconnected; _activePeripheralId = nil }
            throw BleV2AdapterError.sessionHeldByCompanion
        }
        try withLock {
            guard _state == .connecting else { throw BleV2AdapterError.sessionHeldByCompanion }
            _activePeripheralId = peripheralId
            _state = .connected
            _lastWatchActivityMs = nowMs
            _pendingChunkCount = 0
        }
    }

    public func startHandshake(phoneNonce16: Data, nowMs: UInt64) throws -> Data {
        let maxWriteLen = central.maxWriteValueLength
        let (step1, chunks): (Data, [Data]) = try withLock {
            guard _activePeripheralId != nil,
                  _state != .disconnected, _state != .linkLost, _state != .yieldedToCompanion else {
                throw BleV2AdapterError.notConnected
            }
            guard phoneNonce16.count == 16 else { throw BleV2AdapterError.invalidNonceLength }
            let payload = try core.bleV2StartAuth(phoneNonce16: phoneNonce16)
            return (payload, try reserveChunksLocked(for: payload, maxWriteLength: maxWriteLen))
        }
        try writeReservedChunksUnlocked(chunks)
        return try withLock {
            guard _activePeripheralId != nil, _state != .disconnected, _state != .yieldedToCompanion else {
                throw BleV2AdapterError.notConnected
            }
            _state = .step1Sent
            _lastWatchActivityMs = nowMs
            return step1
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
        let maxWriteLen = central.maxWriteValueLength
        let (step3, chunks): (Data, [Data]) = try withLock {
            guard _state == .step2Verified else { throw BleV2AdapterError.notAuthenticated }
            guard leastPrivilegeCapability != 0, ~leastPrivilegeCapability != 0 else {
                throw BleV2AdapterError.invalidCapabilityMask
            }
            let trimmed = phoneName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { throw BleV2AdapterError.emptyPhoneName }
            let payload = try core.bleV2BuildStep3(leastPrivilegeCapability: leastPrivilegeCapability, phoneName: trimmed)
            return (payload, try reserveChunksLocked(for: payload, maxWriteLength: maxWriteLen))
        }
        try writeReservedChunksUnlocked(chunks)
        return try withLock {
            guard _activePeripheralId != nil, _state == .step2Verified else {
                throw BleV2AdapterError.notAuthenticated
            }
            _state = .authenticated
            _lastWatchActivityMs = nowMs
            return step3
        }
    }

    public func sendEncryptedUwpFrame(_ plaintext: Data, nowMs: UInt64) throws -> Int {
        let maxWriteLen = central.maxWriteValueLength
        let chunks: [Data] = try withLock {
            guard _state == .authenticated, _activePeripheralId != nil else { throw BleV2AdapterError.notAuthenticated }
            guard !plaintext.isEmpty else { throw BleV2AdapterError.emptyPayload }
            let encrypted = try core.bleV2EncryptFrame(plaintext: plaintext)
            return try reserveChunksLocked(for: encrypted, maxWriteLength: maxWriteLen)
        }
        try writeReservedChunksUnlocked(chunks)
        return chunks.count
    }

    public func sendRawMassPayload(_ payload: Data, nowMs: UInt64) throws -> Int {
        try sendEncryptedUwpFrame(payload, nowMs: nowMs)
    }

    public func acknowledgeChunksWritten(_ count: Int, nowMs: UInt64) {
        withLock {
            _pendingChunkCount = max(0, _pendingChunkCount - max(0, count))
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
        }
    }

    public func handleIncomingNotify005F(_ ciphertext: Data, nowMs: UInt64) throws -> Data {
        let (plaintext, callback): (Data, ((Data) -> Void)?) = try withLock {
            guard !ciphertext.isEmpty else { throw BleV2AdapterError.emptyPayload }
            let plain = try core.bleV2DecryptFrame(ciphertext: ciphertext)
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
            return (plain, _onDecryptedUwpFrame)
        }
        callback?(plaintext)
        return plaintext
    }

    @discardableResult
    public func evaluateAutoYield(nowMs: UInt64) -> Bool {
        let yieldTarget: UUID? = withLock {
            guard let pid = _activePeripheralId, _state != .yieldedToCompanion,
                  core.bleV2ShouldYieldIdle(nowMs: nowMs) else { return nil }
            _activePeripheralId = nil
            _matchedCandidateIndex = nil
            _pendingChunkCount = 0
            _state = .yieldedToCompanion
            _yieldCount += 1
            return pid
        }
        guard let pid = yieldTarget else { return false }
        central.cancelPeripheralConnection(peripheralId: pid)
        return true
    }

    public func yieldConnectionNow() {
        let yieldTarget: UUID? = withLock {
            guard let pid = _activePeripheralId else { return nil }
            _activePeripheralId = nil
            _matchedCandidateIndex = nil
            _pendingChunkCount = 0
            _state = .yieldedToCompanion
            _yieldCount += 1
            return pid
        }
        if let pid = yieldTarget { central.cancelPeripheralConnection(peripheralId: pid) }
    }

    public func checkLinkWatchdog(nowMs: UInt64) throws {
        try withLock {
            guard _state == .authenticated, _activePeripheralId != nil else { return }
            if nowMs >= _lastWatchActivityMs && (nowMs - _lastWatchActivityMs) > BleV2Constants.linkLossTimeoutMs {
                _state = .linkLost
                throw BleV2AdapterError.linkLost
            }
        }
    }

    private func reserveChunksLocked(for payload: Data, maxWriteLength: Int) throws -> [Data] {
        let effectiveChunk = max(20, min(configuredChunkBytes, maxWriteLength))
        let needed = (payload.count + effectiveChunk - 1) / effectiveChunk
        guard _pendingChunkCount + needed <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
        var chunks: [Data] = []
        chunks.reserveCapacity(needed)
        var offset = 0
        while offset < payload.count {
            let end = min(payload.count, offset + effectiveChunk)
            chunks.append(payload.subdata(in: offset..<end))
            offset = end
        }
        _pendingChunkCount += chunks.count
        return chunks
    }

    private func writeReservedChunksUnlocked(_ chunks: [Data]) throws {
        var written = 0
        do {
            for chunk in chunks {
                try central.writeChunkTo005E(chunk)
                written += 1
            }
            withLock { _sentChunkCount += written }
        } catch {
            let unwritten = chunks.count - written
            withLock {
                _sentChunkCount += written
                _pendingChunkCount = max(0, _pendingChunkCount - unwritten)
            }
            throw error
        }
    }
}
