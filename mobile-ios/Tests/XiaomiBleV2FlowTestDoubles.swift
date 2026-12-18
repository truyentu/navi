import Foundation
@testable import XiaomiIosBleV2

final class PacedAsyncBleCentralClient: BleCentralClientProtocol {
    private let lock = NSLock()
    private let ackQueue = DispatchQueue(label: "test.ble.paced.ack", attributes: .concurrent)
    private let ackGroup = DispatchGroup()

    var isBluetoothPoweredOn = true
    var restorationIdentifier = BleV2Constants.restorationIdentifier
    var maxWriteValueLength = 244
    var isConnectionAsync = false
    var autoAckWrites = true
    var syncAckWrites = false
    var backpressureEveryN = 0
    var yieldDuringWrite = false
    var fireReadySynchronouslyInConnect = false

    var onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)?
    var onDidBecomeReady: ((UUID) -> Void)?
    var onDidReceiveNotify005F: ((Data) -> Void)?
    var onDidCompleteWrite005E: ((Int, Error?) -> Void)?
    var onReadyToWrite005E: (() -> Void)?
    var onDidRestorePeripherals: (([UUID]) -> Void)?
    var onDidDisconnect: ((UUID, Error?) -> Void)?

    private var _connectedPeripheralId: UUID?
    private var _canWrite = true
    private var _stallAfterWrittenCount: Int?
    private var _spuriousReadyOnQueueFull = false
    private var _syncWriteError: Error?
    private var _syncWriteErrorAfterWrittenCount: Int?
    private var _writtenChunks: [Data] = []
    private var _writeAttempts = 0
    private var _backpressureHits = 0

    var connectedPeripheralId: UUID? { lock.lock(); defer { lock.unlock() }; return _connectedPeripheralId }
    var canWriteWithoutResponse: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _canWrite }
        set { lock.lock(); _canWrite = newValue; lock.unlock() }
    }
    var stallAfterWrittenCount: Int? {
        get { lock.lock(); defer { lock.unlock() }; return _stallAfterWrittenCount }
        set { lock.lock(); _stallAfterWrittenCount = newValue; lock.unlock() }
    }
    var spuriousReadyOnQueueFull: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _spuriousReadyOnQueueFull }
        set { lock.lock(); _spuriousReadyOnQueueFull = newValue; lock.unlock() }
    }
    var syncWriteError: Error? {
        get { lock.lock(); defer { lock.unlock() }; return _syncWriteError }
        set { lock.lock(); _syncWriteError = newValue; lock.unlock() }
    }
    var syncWriteErrorAfterWrittenCount: Int? {
        get { lock.lock(); defer { lock.unlock() }; return _syncWriteErrorAfterWrittenCount }
        set { lock.lock(); _syncWriteErrorAfterWrittenCount = newValue; lock.unlock() }
    }
    var writtenChunks: [Data] { lock.lock(); defer { lock.unlock() }; return _writtenChunks }
    var backpressureHits: Int { lock.lock(); defer { lock.unlock() }; return _backpressureHits }

    func startScanningForFE95() {}
    func connect(peripheralId: UUID) throws {
        if !isConnectionAsync {
            lock.lock(); _connectedPeripheralId = peripheralId; lock.unlock()
            return
        }
        if fireReadySynchronouslyInConnect {
            lock.lock(); _connectedPeripheralId = peripheralId; let cb = onDidBecomeReady; lock.unlock()
            cb?(peripheralId)
        }
    }
    func cancelPeripheralConnection(peripheralId: UUID) {
        lock.lock(); if _connectedPeripheralId == peripheralId { _connectedPeripheralId = nil }; lock.unlock()
    }
    func waitForAllAcks(timeout: TimeInterval = 5.0) -> Bool {
        ackGroup.wait(timeout: .now() + timeout) == .success
    }

    func writeChunkTo005E(_ chunk: Data) throws {
        if yieldDuringWrite { Thread.sleep(forTimeInterval: 0.0001) }
        var shouldTriggerBackpressure = false
        lock.lock()
        _writeAttempts += 1
        if !_canWrite {
            _backpressureHits += 1
            lock.unlock()
            throw BleV2AdapterError.queueFull
        }
        if let stallAt = _stallAfterWrittenCount, _writtenChunks.count >= stallAt {
            _backpressureHits += 1
            let fireSpurious = _spuriousReadyOnQueueFull
            let readyCb = onReadyToWrite005E
            lock.unlock()
            if fireSpurious { readyCb?() }
            throw BleV2AdapterError.queueFull
        }
        if backpressureEveryN > 0 && (_writeAttempts % backpressureEveryN == 0) {
            _canWrite = false
            _backpressureHits += 1
            shouldTriggerBackpressure = true
        }
        if shouldTriggerBackpressure {
            lock.unlock()
            ackGroup.enter()
            ackQueue.asyncAfter(deadline: .now() + .microseconds(150)) { [weak self] in
                defer { self?.ackGroup.leave() }
                guard let self else { return }
                self.lock.lock(); self._canWrite = true; let cb = self.onReadyToWrite005E; self.lock.unlock()
                cb?()
            }
            throw BleV2AdapterError.queueFull
        }
        _writtenChunks.append(chunk)
        if let stallAt = _stallAfterWrittenCount, _writtenChunks.count >= stallAt, !_spuriousReadyOnQueueFull {
            _canWrite = false
        }
        let doSync = syncAckWrites
        let doAsync = autoAckWrites && !syncAckWrites
        let shouldErr = _syncWriteErrorAfterWrittenCount.map { _writtenChunks.count >= $0 } ?? true
        let writeErr = shouldErr ? _syncWriteError : nil
        let completeCb = onDidCompleteWrite005E
        let readyCb = onReadyToWrite005E
        lock.unlock()

        if let writeErr {
            completeCb?(1, writeErr)
        } else if doSync {
            completeCb?(1, nil)
        } else if doAsync {
            ackGroup.enter()
            ackQueue.asyncAfter(deadline: .now() + .microseconds(100)) { [weak self] in
                defer { self?.ackGroup.leave() }
                completeCb?(1, nil)
                readyCb?()
            }
        }
    }
}

final class StrictNonceBleV2Core: BleV2CoreDelegate {
    private let lock = NSLock()
    private var authenticated = false
    private var txNonce: UInt16 = 0
    private var _encryptCalls = 0
    var decryptCalls = 0
    var emitTaggedThreeChunkFrame = false
    var ciphertextOverheadBytes = 0
    var encryptCalls: Int { lock.lock(); defer { lock.unlock() }; return _encryptCalls }

    func bleV2StartAuth(phoneNonce16: Data) throws -> Data { Data([0x01, 0x00]) + phoneNonce16 }
    func bleV2VerifyStep2Candidates(phoneNonce16: Data, watchNonce16: Data, watchHmac32: Data, candidateKeys: [Data]) throws -> BleV2Step2Outcome {
        BleV2Step2Outcome(matched: true, matchedCandidateIdx: 0, sessionEncKey: Data(repeating: 1, count: 16), sessionDecKey: Data(repeating: 2, count: 16))
    }
    func bleV2BuildStep3(leastPrivilegeCapability: UInt32, phoneName: String) throws -> Data {
        lock.lock(); authenticated = true; lock.unlock()
        return Data([0x03, UInt8(leastPrivilegeCapability & 0xFF)]) + Data(phoneName.utf8)
    }
    func bleV2EncryptFrame(plaintext: Data) throws -> Data {
        lock.lock(); _encryptCalls += 1; lock.unlock()
        if !emitTaggedThreeChunkFrame {
            return ciphertextOverheadBytes > 0 ? (plaintext + Data(repeating: 0xEE, count: ciphertextOverheadBytes)) : plaintext
        }
        lock.lock(); txNonce &+= 1; let nonce = txNonce; lock.unlock()
        let hi = UInt8((nonce >> 8) & 0xFF), lo = UInt8(nonce & 0xFF)
        var out = Data()
        out.reserveCapacity(600)
        for (idx, len) in [(UInt8(0), 244), (UInt8(1), 244), (UInt8(2), 112)] {
            out.append(contentsOf: [hi, lo, idx])
            out.append(Data(repeating: lo, count: len - 3))
        }
        return out
    }
    func bleV2DecryptFrame(ciphertext: Data) throws -> Data {
        lock.lock(); decryptCalls += 1; let ok = authenticated; lock.unlock()
        guard ok else { throw BleV2AdapterError.notAuthenticated }
        return ciphertext
    }
    func bleV2ShouldYieldIdle(nowMs: UInt64) -> Bool { false }
}
