import Foundation

extension BleV2Transport {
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
            _connectingPeripheralId = nil
            _activePeripheralId = pid
            if _state == .connecting || _state == .disconnected { _state = .connected }
            _lastWatchActivityMs = max(_lastWatchActivityMs, nowMs)
            _pendingChunkCount = 0
            return _onReadyForHandshake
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
            return _onWriteCapacityAvailable
        }
        broadcastCapacityCondition()
        cb?()
    }

    func handleWriteCompleted(count: Int) {
        let cb: (() -> Void)? = withLock {
            _pendingChunkCount = max(0, _pendingChunkCount - max(0, count))
            _writeReadyEpoch &+= 1
            return _onWriteCapacityAvailable
        }
        broadcastCapacityCondition()
        cb?()
    }

    func notifyWriteCapacityUnlocked() {
        let cb: (() -> Void)? = withLock {
            _writeReadyEpoch &+= 1
            return _onWriteCapacityAvailable
        }
        broadcastCapacityCondition()
        cb?()
    }

    func broadcastCapacityCondition() {
        capacityCondition.lock()
        capacityCondition.broadcast()
        capacityCondition.unlock()
    }

    func reserveChunksLocked(for payload: Data, maxWriteLength: Int) throws -> [Data] {
        let effectiveChunk = max(20, min(configuredChunkBytes, maxWriteLength))
        let chunks = splitIntoChunks(payload, chunkSize: effectiveChunk)
        guard _pendingChunkCount + chunks.count <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
        _pendingChunkCount += chunks.count
        return chunks
    }

    func writeReservedChunksUnderTxLock(_ chunks: [Data], deadlineMonoMs: UInt64) throws {
        var written = 0
        do {
            for chunk in chunks {
                while true {
                    let epochBefore = withLock { _writeReadyEpoch }
                    do {
                        try central.writeChunkTo005E(chunk)
                        written += 1
                        break
                    } catch BleV2AdapterError.queueFull where deadlineMonoMs > 0 {
                        try waitForCentralRetry(sinceEpoch: epochBefore, deadlineMonoMs: deadlineMonoMs)
                    }
                }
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

    private func sendEncryptedPayload(_ plaintext: Data, nowMs: UInt64, waitTimeoutMs: UInt64) throws -> Int {
        txWriteLock.lock(); defer { txWriteLock.unlock() }
        guard !plaintext.isEmpty else { throw BleV2AdapterError.emptyPayload }
        let deadlineMonoMs: UInt64 = waitTimeoutMs > 0 ? (Self.monotonicNowMs() &+ waitTimeoutMs) : 0
        let maxWriteLen = central.maxWriteValueLength
        let effectiveChunk = max(20, min(configuredChunkBytes, maxWriteLen))
        let preCheckNeeded = max(1, (plaintext.count + effectiveChunk - 1) / effectiveChunk)
        guard preCheckNeeded <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
        if deadlineMonoMs > 0 {
            try waitForWriteCapacity(neededChunks: preCheckNeeded, deadlineMonoMs: deadlineMonoMs)
        }

        let (chunks, reserved) = try withLock { () throws -> ([Data], Bool) in
            guard _state == .authenticated, _activePeripheralId != nil else { throw BleV2AdapterError.notAuthenticated }
            guard _pendingChunkCount + preCheckNeeded <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
            let encrypted = try core.bleV2EncryptFrame(plaintext: plaintext)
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
                guard _state == .authenticated, _activePeripheralId != nil else { throw BleV2AdapterError.notAuthenticated }
                guard _pendingChunkCount + chunks.count <= maxPendingChunks else { throw BleV2AdapterError.queueFull }
                _pendingChunkCount += chunks.count
            }
        }
        try writeReservedChunksUnderTxLock(chunks, deadlineMonoMs: deadlineMonoMs)
        return chunks.count
    }

    private func waitForWriteCapacity(neededChunks: Int, deadlineMonoMs: UInt64) throws {
        capacityCondition.lock(); defer { capacityCondition.unlock() }
        while true {
            let centralReady = central.canWriteWithoutResponse
            let check = withLock { () -> Result<Bool, BleV2AdapterError> in
                if _state == .linkLost { return .failure(.linkLost) }
                guard _state == .authenticated, _activePeripheralId != nil else { return .failure(.notAuthenticated) }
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

    private func waitForCentralRetry(sinceEpoch: UInt64, deadlineMonoMs: UInt64) throws {
        capacityCondition.lock(); defer { capacityCondition.unlock() }
        let centralReady = central.canWriteWithoutResponse
        let check = withLock { () -> Result<Bool, BleV2AdapterError> in
            if _state == .linkLost { return .failure(.linkLost) }
            guard _state == .authenticated, _activePeripheralId != nil else { return .failure(.notAuthenticated) }
            return .success(_writeReadyEpoch != sinceEpoch && centralReady)
        }
        switch check {
        case .failure(let err): throw err
        case .success(true): return
        case .success(false):
            let now = Self.monotonicNowMs()
            guard now < deadlineMonoMs else { throw BleV2AdapterError.queueFull }
            let sliceMs = min(deadlineMonoMs - now, 25)
            _ = capacityCondition.wait(until: Date(timeIntervalSinceNow: Double(sliceMs) / 1_000.0))
            let postErr = withLock { () -> BleV2AdapterError? in
                if _state == .linkLost { return .linkLost }
                guard _state == .authenticated, _activePeripheralId != nil else { return .notAuthenticated }
                return nil
            }
            if let postErr { throw postErr }
        }
    }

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
