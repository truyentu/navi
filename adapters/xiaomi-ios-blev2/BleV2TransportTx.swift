import Foundation

extension BleV2Transport {
    private static let estimatedCipherOverheadBytes = 28
    private static let midFrameRetryWindowMs: UInt64 = 250

    public var onWriteError: ((Error) -> Void)? {
        get { withLock { _onWriteError } }
        set { withLock { _onWriteError = newValue } }
    }

    func withTxWriteLock<T>(_ body: () throws -> T) rethrows -> T {
        txWriteLock.lock()
        withLock { _isTxWriteActive = true; _deferredCapacityNotify = false; _deferredWriteError = nil }
        var succeeded = false
        defer {
            let (capCb, errCb, errVal) = withLock { finishTxWriteLocked(succeeded: succeeded) }
            txWriteLock.unlock()
            if let errVal { errCb?(errVal) } else { capCb?() }
        }
        let result = try body()
        succeeded = true
        return result
    }

    private func finishTxWriteLocked(succeeded: Bool) -> ((() -> Void)?, ((Error) -> Void)?, Error?) {
        _isTxWriteActive = false
        let errVal = _deferredWriteError
        let shouldCap = succeeded && errVal == nil && _deferredCapacityNotify
        _deferredWriteError = nil; _deferredCapacityNotify = false
        return (shouldCap ? _onWriteCapacityAvailable : nil, errVal != nil ? _onWriteError : nil, errVal)
    }

    private func validateTxStateLocked(requireAuthenticated: Bool) -> BleV2AdapterError? {
        if let err = _lastWriteError {
            _lastWriteError = nil
            return .coreFailure(err.localizedDescription)
        }
        if _state == .linkLost { return .linkLost }
        if requireAuthenticated {
            return (_state == .authenticated && _activePeripheralId != nil) ? nil : .notAuthenticated
        }
        return (_activePeripheralId != nil && _state != .disconnected && _state != .yieldedToCompanion) ? nil : .notConnected
    }

    public func handleIncomingNotify005F(_ data: Data, nowMs: UInt64) throws -> Data {
        enum Route { case handshake(Data, ((Data) -> Void)?), decrypted(Data, ((Data) -> Void)?) }
        let route: Route = try withLock {
            guard !data.isEmpty else { throw BleV2AdapterError.emptyPayload }
            if _state == .authenticated {
                let plain = try core.bleV2DecryptFrame(ciphertext: data)
                _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
                return .decrypted(plain, _onDecryptedUwpFrame)
            }
            guard _state == .connected || _state == .step1Sent || _state == .step2Verified else {
                throw BleV2AdapterError.notConnected
            }
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
            return .handshake(data, _onHandshakeNotify005F)
        }
        switch route {
        case .handshake(let raw, let cb): cb?(raw); return raw
        case .decrypted(let plain, let cb): cb?(plain); return plain
        }
    }

    func handlePeripheralReady(_ pid: UUID, nowMs: UInt64) {
        let cb: ((UUID) -> Void)? = withLock {
            guard _connectingPeripheralId == pid || _activePeripheralId == pid else { return nil }
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
            if _state == .connecting || _state == .disconnected {
                _connectingPeripheralId = nil
                _activePeripheralId = pid
                _state = .connected
                _pendingChunkCount = 0
                _lastWriteError = nil
                return _onReadyForHandshake
            }
            if _state == .connected && _activePeripheralId == pid { return _onReadyForHandshake }
            return nil
        }
        cb?(pid)
    }

    public func sendEncryptedUwpFrame(_ plaintext: Data, nowMs: UInt64) throws -> Int {
        try sendEncryptedPayload(plaintext, nowMs: nowMs, waitTimeoutMs: 0)
    }

    public func sendRawMassPayload(_ payload: Data, nowMs: UInt64, waitTimeoutMs: UInt64 = 0) throws -> Int {
        try sendEncryptedPayload(payload, nowMs: nowMs, waitTimeoutMs: waitTimeoutMs)
    }

    public func acknowledgeChunksWritten(_ count: Int, nowMs: UInt64) {
        let cb: (() -> Void)? = withLock {
            _pendingChunkCount = max(0, _pendingChunkCount - max(0, count))
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
            _writeReadyEpoch &+= 1
            if _isTxWriteActive { _deferredCapacityNotify = true; return nil }
            return _onWriteCapacityAvailable
        }
        broadcastCapacityCondition()
        cb?()
    }

    func handleWriteCompleted(count: Int, error: Error?) {
        let (capCb, errCb): ((() -> Void)?, ((Error) -> Void)?) = withLock {
            _pendingChunkCount = max(0, _pendingChunkCount - max(0, count))
            _writeReadyEpoch &+= 1
            if let error {
                if _state == .authenticated { _state = .linkLost }
                if _isTxWriteActive {
                    _lastWriteError = error; _deferredWriteError = error; _deferredCapacityNotify = false
                    return (nil, nil)
                }
                return (nil, _onWriteError)
            }
            if _isTxWriteActive { _deferredCapacityNotify = true; return (nil, nil) }
            return (_onWriteCapacityAvailable, nil)
        }
        broadcastCapacityCondition()
        if let error { errCb?(error) } else { capCb?() }
    }

    func notifyWriteCapacityUnlocked() {
        let cb: (() -> Void)? = withLock {
            _writeReadyEpoch &+= 1
            if _isTxWriteActive { _deferredCapacityNotify = true; return nil }
            return _onWriteCapacityAvailable
        }
        broadcastCapacityCondition()
        cb?()
    }

    func broadcastCapacityCondition() { capacityCondition.lock(); capacityCondition.broadcast(); capacityCondition.unlock() }

    func reserveChunksLocked(for payload: Data, maxWriteLength: Int) throws -> [Data] {
        let effectiveChunk = max(20, min(configuredChunkBytes, maxWriteLength))
        let chunks = splitIntoChunks(payload, chunkSize: effectiveChunk)
        guard _pendingChunkCount + chunks.count <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
        _pendingChunkCount += chunks.count
        return chunks
    }

    func writeReservedChunksUnderTxLock(_ chunks: [Data], deadlineMonoMs: UInt64, requireAuthenticated: Bool) throws {
        var written = 0
        var effectiveDeadline = deadlineMonoMs
        do {
            for chunk in chunks {
                var allowImmediateReady = true
                while true {
                    let (epochBefore, priorErr): (UInt64, Error?) = withLock {
                        let err = _lastWriteError
                        if err != nil { _lastWriteError = nil }
                        return (_writeReadyEpoch, err)
                    }
                    if let priorErr { throw BleV2AdapterError.coreFailure(priorErr.localizedDescription) }
                    do {
                        try central.writeChunkTo005E(chunk)
                        written += 1
                        break
                    } catch BleV2AdapterError.queueFull {
                        if effectiveDeadline == 0 && written > 0 {
                            effectiveDeadline = Self.saturatingAdd(Self.monotonicNowMs(), Self.midFrameRetryWindowMs)
                        }
                        guard effectiveDeadline > 0 else { throw BleV2AdapterError.queueFull }
                        allowImmediateReady = try waitForCentralRetry(
                            sinceEpoch: epochBefore, deadlineMonoMs: effectiveDeadline,
                            requireAuthenticated: requireAuthenticated, allowImmediateReady: allowImmediateReady
                        )
                    }
                }
            }
        } catch {
            let unwritten = chunks.count - written
            withLock {
                _sentChunkCount += written
                _pendingChunkCount = max(0, _pendingChunkCount - unwritten)
            }
            throw error
        }
        let postErr: Error? = withLock {
            _sentChunkCount += written
            let err = _lastWriteError
            if err != nil { _lastWriteError = nil }
            return err
        }
        if let postErr { throw BleV2AdapterError.coreFailure(postErr.localizedDescription) }
    }

    private func sendEncryptedPayload(_ plaintext: Data, nowMs: UInt64, waitTimeoutMs: UInt64) throws -> Int {
        try withTxWriteLock {
            guard !plaintext.isEmpty else { throw BleV2AdapterError.emptyPayload }
            let deadlineMonoMs: UInt64 = waitTimeoutMs > 0 ? Self.saturatingAdd(Self.monotonicNowMs(), waitTimeoutMs) : 0
            let effectiveChunk = max(20, min(configuredChunkBytes, central.maxWriteValueLength))
            let rawNeeded = max(1, (plaintext.count + effectiveChunk - 1) / effectiveChunk)
            guard rawNeeded <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
            let preCheckNeeded = min(maxPendingChunks, max(1, (plaintext.count + Self.estimatedCipherOverheadBytes + effectiveChunk - 1) / effectiveChunk))
            if deadlineMonoMs > 0 { try waitForWriteCapacity(neededChunks: preCheckNeeded, deadlineMonoMs: deadlineMonoMs) }
            let centralReady = central.canWriteWithoutResponse
            var didEncrypt = false
            do {
                let (chunks, reserved) = try withLock { () throws -> ([Data], Bool) in
                    if let err = validateTxStateLocked(requireAuthenticated: true) { throw err }
                    if deadlineMonoMs == 0 && !centralReady { throw BleV2AdapterError.queueFull }
                    guard _pendingChunkCount + preCheckNeeded <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
                    let encrypted = try core.bleV2EncryptFrame(plaintext: plaintext)
                    didEncrypt = true
                    let split = splitIntoChunks(encrypted, chunkSize: effectiveChunk)
                    guard split.count <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
                    if _pendingChunkCount + split.count <= maxPendingChunks {
                        _pendingChunkCount += split.count
                        return (split, true)
                    }
                    if deadlineMonoMs == 0 { throw BleV2AdapterError.queueFull }
                    return (split, false)
                }
                if !reserved {
                    try waitForWriteCapacity(neededChunks: chunks.count, deadlineMonoMs: deadlineMonoMs)
                    try withLock {
                        if let err = validateTxStateLocked(requireAuthenticated: true) { throw err }
                        guard _pendingChunkCount + chunks.count <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
                        _pendingChunkCount += chunks.count
                    }
                }
                try writeReservedChunksUnderTxLock(chunks, deadlineMonoMs: deadlineMonoMs, requireAuthenticated: true)
                return chunks.count
            } catch {
                if didEncrypt {
                    let lost = withLock { () -> Bool in guard _state == .authenticated else { return false }; _state = .linkLost; return true }
                    if lost { broadcastCapacityCondition() }
                }
                throw error
            }
        }
    }

    private func waitForWriteCapacity(neededChunks: Int, deadlineMonoMs: UInt64) throws {
        capacityCondition.lock(); defer { capacityCondition.unlock() }
        while true {
            let centralReady = central.canWriteWithoutResponse
            let check = withLock { () -> Result<Bool, BleV2AdapterError> in
                if let err = validateTxStateLocked(requireAuthenticated: true) { return .failure(err) }
                return .success(_pendingChunkCount + neededChunks <= maxPendingChunks && centralReady)
            }
            switch check {
            case .failure(let err): throw err
            case .success(true): return
            case .success(false):
                let now = Self.monotonicNowMs()
                guard now < deadlineMonoMs else { throw BleV2AdapterError.queueFull }
                let sliceMs = min(deadlineMonoMs - now, 50)
                _ = capacityCondition.wait(until: Date(timeIntervalSinceNow: Double(sliceMs) / 1_000.0))
            }
        }
    }

    private func waitForCentralRetry(
        sinceEpoch: UInt64, deadlineMonoMs: UInt64, requireAuthenticated: Bool, allowImmediateReady: Bool
    ) throws -> Bool {
        capacityCondition.lock(); defer { capacityCondition.unlock() }
        let centralReady = central.canWriteWithoutResponse
        let check = withLock { () -> Result<Bool, BleV2AdapterError> in
            if let err = validateTxStateLocked(requireAuthenticated: requireAuthenticated) { return .failure(err) }
            return .success(_writeReadyEpoch != sinceEpoch && centralReady)
        }
        switch check {
        case .failure(let err): throw err
        case .success(let ready):
            let now = Self.monotonicNowMs()
            guard now < deadlineMonoMs else { throw BleV2AdapterError.queueFull }
            if ready && allowImmediateReady { return false }
            let target = min(deadlineMonoMs, Self.saturatingAdd(now, ready ? 5 : 25))
            var cur = now
            repeat {
                _ = capacityCondition.wait(until: Date(timeIntervalSinceNow: Double(target - cur) / 1_000.0))
                if let postErr = withLock({ validateTxStateLocked(requireAuthenticated: requireAuthenticated) }) { throw postErr }
                cur = Self.monotonicNowMs()
            } while ready && cur < target
            return !ready
        }
    }

    private static func saturatingAdd(_ a: UInt64, _ b: UInt64) -> UInt64 { let (s, o) = a.addingReportingOverflow(b); return o ? .max : s }

    private func splitIntoChunks(_ payload: Data, chunkSize: Int) -> [Data] {
        var chunks: [Data] = []
        chunks.reserveCapacity(max(1, (payload.count + chunkSize - 1) / chunkSize))
        var offset = 0
        while offset < payload.count {
            let end = min(payload.count, offset + chunkSize)
            chunks.append(payload.subdata(in: offset..<end))
            offset = end
        }
        return chunks
    }
}
