import Foundation

public struct BleV2Step2Outcome: Equatable, Sendable {
    public let matched: Bool
    public let matchedCandidateIdx: UInt32?
    public let sessionEncKey: Data?
    public let sessionDecKey: Data?

    public init(matched: Bool, matchedCandidateIdx: UInt32?, sessionEncKey: Data?, sessionDecKey: Data?) {
        self.matched = matched
        self.matchedCandidateIdx = matchedCandidateIdx
        self.sessionEncKey = sessionEncKey
        self.sessionDecKey = sessionDecKey
    }
}

public protocol BleV2CoreDelegate: AnyObject {
    func bleV2StartAuth(phoneNonce16: Data) throws -> Data
    func bleV2VerifyStep2Candidates(
        phoneNonce16: Data,
        watchNonce16: Data,
        watchHmac32: Data,
        candidateKeys: [Data]
    ) throws -> BleV2Step2Outcome
    func bleV2BuildStep3(leastPrivilegeCapability: UInt32, phoneName: String) throws -> Data
    func bleV2EncryptFrame(plaintext: Data) throws -> Data
    func bleV2DecryptFrame(ciphertext: Data) throws -> Data
    func bleV2ShouldYieldIdle(nowMs: UInt64) -> Bool
}

public enum BleV2ConnectionState: String, Equatable, Sendable {
    case disconnected, scanning, connecting, connected
    case step1Sent, step2Verified, authenticated, yieldedToCompanion, linkLost
}

public enum BleV2AdapterError: Error, Equatable, Sendable {
    case notConnected
    case notAuthenticated
    case invalidNonceLength
    case invalidHmacLength
    case authKeyRejected
    case invalidCapabilityMask
    case emptyPhoneName
    case emptyPayload
    case queueFull
    case sessionHeldByCompanion
    case linkLost
    case coreFailure(String)
}

public final class BleV2Transport {
    public private(set) var state: BleV2ConnectionState = .disconnected
    public private(set) var activePeripheralId: UUID?
    public private(set) var matchedCandidateIndex: UInt32?
    public private(set) var lastWatchActivityMs: UInt64 = 0
    public private(set) var yieldCount: Int = 0
    public private(set) var sentChunkCount: Int = 0
    public private(set) var pendingChunkCount: Int = 0
    public var onDecryptedUwpFrame: ((Data) -> Void)?

    private let lock = NSLock()
    private let core: BleV2CoreDelegate
    private let central: BleCentralClientProtocol
    private let configuredChunkBytes: Int
    private let maxPendingChunks: Int

    public init(
        core: BleV2CoreDelegate,
        central: BleCentralClientProtocol,
        chunkBytes: Int = BleV2Constants.defaultChunkBytes,
        maxPendingChunks: Int = BleV2Constants.maxPendingChunks
    ) {
        self.core = core
        self.central = central
        self.configuredChunkBytes = max(20, min(512, chunkBytes))
        self.maxPendingChunks = max(1, maxPendingChunks)
        self.central.onDidReceiveNotify005F = { [weak self] data in
            guard let self else { return }
            _ = try? self.handleIncomingNotify005F(data, nowMs: self.lastWatchActivityMs)
        }
        self.central.onDidRestorePeripherals = { [weak self] ids in
            guard let self else { return }
            self.restoreConnectedPeripherals(ids, nowMs: self.lastWatchActivityMs)
        }
        self.central.onDidDisconnect = { [weak self] pid, _ in
            guard let self else { return }
            self.lock.lock(); defer { self.lock.unlock() }
            guard self.activePeripheralId == pid else { return }
            if self.state != .yieldedToCompanion { self.state = .disconnected }
            self.activePeripheralId = nil
            self.pendingChunkCount = 0
        }
    }

    public func restoreConnectedPeripherals(_ peripheralIds: [UUID], nowMs: UInt64) {
        lock.lock(); defer { lock.unlock() }
        guard let first = peripheralIds.first else { return }
        activePeripheralId = first
        state = .connected
        lastWatchActivityMs = nowMs
        pendingChunkCount = 0
    }

    public func connect(peripheralId: UUID, nowMs: UInt64) throws {
        lock.lock(); defer { lock.unlock() }
        state = .connecting
        do {
            try central.connect(peripheralId: peripheralId)
        } catch let adapterErr as BleV2AdapterError {
            state = .disconnected
            throw adapterErr
        } catch {
            state = .disconnected
            throw BleV2AdapterError.sessionHeldByCompanion
        }
        activePeripheralId = peripheralId
        state = .connected
        lastWatchActivityMs = nowMs
        pendingChunkCount = 0
    }

    public func startHandshake(phoneNonce16: Data, nowMs: UInt64) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        guard activePeripheralId != nil else { throw BleV2AdapterError.notConnected }
        guard phoneNonce16.count == 16 else { throw BleV2AdapterError.invalidNonceLength }
        let step1 = try core.bleV2StartAuth(phoneNonce16: phoneNonce16)
        _ = try writeChunkedLocked(step1)
        state = .step1Sent
        lastWatchActivityMs = nowMs
        return step1
    }

    public func handleStep2Challenge(
        phoneNonce16: Data,
        watchNonce16: Data,
        watchHmac32: Data,
        candidateKeys: [Data],
        nowMs: UInt64
    ) throws -> BleV2Step2Outcome {
        lock.lock(); defer { lock.unlock() }
        guard state == .step1Sent else { throw BleV2AdapterError.notConnected }
        guard phoneNonce16.count == 16, watchNonce16.count == 16 else { throw BleV2AdapterError.invalidNonceLength }
        guard watchHmac32.count == 32 else { throw BleV2AdapterError.invalidHmacLength }
        guard !candidateKeys.isEmpty else { throw BleV2AdapterError.authKeyRejected }
        let outcome = try core.bleV2VerifyStep2Candidates(
            phoneNonce16: phoneNonce16, watchNonce16: watchNonce16,
            watchHmac32: watchHmac32, candidateKeys: candidateKeys
        )
        guard outcome.matched else { throw BleV2AdapterError.authKeyRejected }
        matchedCandidateIndex = outcome.matchedCandidateIdx
        state = .step2Verified
        lastWatchActivityMs = nowMs
        return outcome
    }

    public func sendStep3Capabilities(
        leastPrivilegeCapability: UInt32 = BleV2Constants.defaultLeastPrivilegeCapability,
        phoneName: String,
        nowMs: UInt64
    ) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        guard state == .step2Verified else { throw BleV2AdapterError.notAuthenticated }
        // Guard against zero or all-ones capability mask before calling Core
        guard leastPrivilegeCapability != 0, ~leastPrivilegeCapability != 0 else {
            throw BleV2AdapterError.invalidCapabilityMask
        }
        let trimmed = phoneName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw BleV2AdapterError.emptyPhoneName }
        let step3 = try core.bleV2BuildStep3(leastPrivilegeCapability: leastPrivilegeCapability, phoneName: trimmed)
        _ = try writeChunkedLocked(step3)
        state = .authenticated
        lastWatchActivityMs = nowMs
        return step3
    }

    public func sendEncryptedUwpFrame(_ plaintext: Data, nowMs: UInt64) throws -> Int {
        lock.lock(); defer { lock.unlock() }
        guard state == .authenticated, activePeripheralId != nil else { throw BleV2AdapterError.notAuthenticated }
        guard !plaintext.isEmpty else { throw BleV2AdapterError.emptyPayload }
        let encrypted = try core.bleV2EncryptFrame(plaintext: plaintext)
        return try writeChunkedLocked(encrypted)
    }

    public func sendRawMassPayload(_ payload: Data, nowMs: UInt64) throws -> Int {
        try sendEncryptedUwpFrame(payload, nowMs: nowMs)
    }

    public func acknowledgeChunksWritten(_ count: Int, nowMs: UInt64) {
        lock.lock(); defer { lock.unlock() }
        pendingChunkCount = max(0, pendingChunkCount - max(0, count))
        lastWatchActivityMs = nowMs
    }

    public func handleIncomingNotify005F(_ ciphertext: Data, nowMs: UInt64) throws -> Data {
        let plaintext: Data
        let callback: ((Data) -> Void)?
        lock.lock()
        do {
            guard !ciphertext.isEmpty else { throw BleV2AdapterError.emptyPayload }
            plaintext = try core.bleV2DecryptFrame(ciphertext: ciphertext)
            lastWatchActivityMs = nowMs
            callback = onDecryptedUwpFrame
            lock.unlock()
        } catch {
            lock.unlock()
            throw error
        }
        callback?(plaintext)
        return plaintext
    }

    @discardableResult
    public func evaluateAutoYield(nowMs: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard let pid = activePeripheralId, state != .yieldedToCompanion else { return false }
        guard core.bleV2ShouldYieldIdle(nowMs: nowMs) else { return false }
        central.cancelPeripheralConnection(peripheralId: pid)
        activePeripheralId = nil
        pendingChunkCount = 0
        state = .yieldedToCompanion
        yieldCount += 1
        return true
    }

    public func yieldConnectionNow() {
        lock.lock(); defer { lock.unlock() }
        guard let pid = activePeripheralId else { return }
        central.cancelPeripheralConnection(peripheralId: pid)
        activePeripheralId = nil
        pendingChunkCount = 0
        state = .yieldedToCompanion
        yieldCount += 1
    }

    public func checkLinkWatchdog(nowMs: UInt64) throws {
        lock.lock(); defer { lock.unlock() }
        guard state == .authenticated, activePeripheralId != nil else { return }
        if nowMs >= lastWatchActivityMs && (nowMs - lastWatchActivityMs) > BleV2Constants.linkLossTimeoutMs {
            state = .linkLost
            throw BleV2AdapterError.linkLost
        }
    }

    private func writeChunkedLocked(_ payload: Data) throws -> Int {
        let effectiveChunk = max(20, min(configuredChunkBytes, central.maxWriteValueLength))
        let needed = (payload.count + effectiveChunk - 1) / effectiveChunk
        guard pendingChunkCount + needed <= maxPendingChunks else {
            throw BleV2AdapterError.queueFull
        }
        var offset = 0
        var written = 0
        while offset < payload.count {
            let end = min(payload.count, offset + effectiveChunk)
            try central.writeChunkTo005E(payload.subdata(in: offset..<end))
            offset = end
            written += 1
        }
        sentChunkCount += written
        pendingChunkCount += written
        return written
    }
}
