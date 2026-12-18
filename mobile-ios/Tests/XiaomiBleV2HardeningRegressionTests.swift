import Foundation
import SQLite3
import XCTest
@testable import NaviApp
@testable import XiaomiIosBleV2

final class XiaomiBleV2HardeningRegressionTests: XCTestCase {
    private func authenticate(_ transport: BleV2Transport, pid: UUID = UUID(), nowMs: UInt64 = 1_000) throws {
        try transport.connect(peripheralId: pid, nowMs: nowMs)
        let n = Data(repeating: 0xAA, count: 16)
        _ = try transport.startHandshake(phoneNonce16: n, nowMs: nowMs + 10)
        _ = try transport.handleStep2Challenge(
            phoneNonce16: n, watchNonce16: Data(repeating: 0xBB, count: 16),
            watchHmac32: Data(repeating: 0xCC, count: 32), candidateKeys: [Data(repeating: 0x11, count: 16)],
            nowMs: nowMs + 20
        )
        _ = try transport.sendStep3Capabilities(phoneName: "iPhone", nowMs: nowMs + 30)
    }

    private func runBounded(
        _ ble: BleV2Transport, _ central: PacedAsyncBleCentralClient, _ work: @escaping () throws -> Void
    ) -> (error: Error?, elapsedMs: UInt64, completed: Bool) {
        let done = XCTestExpectation(description: "bounded BLE TX exits without livelock or deadlock")
        var caught: Error?; var elapsedMs: UInt64 = 0
        DispatchQueue.global(qos: .userInitiated).async {
            let startNs = DispatchTime.now().uptimeNanoseconds
            do { try work() } catch { caught = error }
            elapsedMs = (DispatchTime.now().uptimeNanoseconds - startNs) / 1_000_000
            done.fulfill()
        }
        let ok = XCTWaiter.wait(for: [done], timeout: 2.0) == .completed
        if !ok {
            central.stallAfterWrittenCount = nil; central.spuriousReadyOnQueueFull = false
            central.canWriteWithoutResponse = true; ble.yieldConnectionNow()
        }
        return (caught, elapsedMs, ok)
    }

    func testReentrantOnWriteCapacityAvailableDuringSyncAckDoesNotDeadlock() throws {
        let central = PacedAsyncBleCentralClient()
        central.syncAckWrites = true
        let core = StrictNonceBleV2Core()
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 8)
        try authenticate(ble)

        var followUpSent = false
        let done = expectation(description: "re-entrant onWriteCapacityAvailable finishes without deadlock")
        ble.onWriteCapacityAvailable = {
            if !followUpSent {
                followUpSent = true
                let chunks = try? ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x02, 0x00, 0x99]), nowMs: 2_100)
                XCTAssertEqual(chunks, 1)
                done.fulfill()
            }
        }

        let beforeCount = central.writtenChunks.count
        XCTAssertEqual(try ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x01, 0x00, 0x42]), nowMs: 2_000), 1)
        wait(for: [done], timeout: 2.0)
        XCTAssertEqual(central.writtenChunks.count, beforeCount + 2)
        XCTAssertEqual(ble.pendingChunkCount, 0)
    }

    func testWriteErrorPropagatesInsteadOfSilentSuccessAndSkipsCapacityCallback() throws {
        let central = PacedAsyncBleCentralClient()
        central.syncAckWrites = true
        let core = StrictNonceBleV2Core()
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 8)
        try authenticate(ble)

        var receivedErr: Error?
        var capacityCallbacks = 0
        ble.onWriteError = { receivedErr = $0 }
        ble.onWriteCapacityAvailable = { capacityCallbacks += 1 }

        let sentBefore = ble.sentChunkCount
        central.syncWriteError = NSError(domain: "CBATTErrorDomain", code: 14, userInfo: [NSLocalizedDescriptionKey: "ATT write failed"])
        XCTAssertThrowsError(try ble.sendRawMassPayload(Data(repeating: 0x55, count: 64), nowMs: 3_000, waitTimeoutMs: 500)) { err in
            guard case .coreFailure(let msg)? = err as? BleV2AdapterError else {
                return XCTFail("Expected coreFailure, got \(err)")
            }
            XCTAssertTrue(msg.contains("ATT write failed"))
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleLinkLost.rawValue)
        }
        XCTAssertNotNil(receivedErr)
        XCTAssertEqual(capacityCallbacks, 0, "Write error must not falsely signal capacity available")
        XCTAssertEqual(ble.state, .linkLost, "Write error after encrypt must force .linkLost to prevent AES-CCM nonce desync")
        XCTAssertEqual(ble.pendingChunkCount, 0)
        XCTAssertEqual(ble.sentChunkCount, sentBefore + 1, "postErr must not double-count sentChunkCount")
        central.syncWriteError = nil
        XCTAssertThrowsError(try ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x03, 0x00, 0x01]), nowMs: 3_010)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .linkLost)
        }

        // Multi-chunk: chunk 1 sync-ACKs, chunk 2 errors -> re-entrant onWriteError must not deadlock, must see .linkLost, and suppresses chunk-1 capacity.
        try authenticate(ble, nowMs: 3_020)
        capacityCallbacks = 0
        let sentBeforeMulti = ble.sentChunkCount
        central.syncWriteError = NSError(domain: "CBATTErrorDomain", code: 14, userInfo: [NSLocalizedDescriptionKey: "ATT write failed"])
        central.syncWriteErrorAfterWrittenCount = central.writtenChunks.count + 2
        var capBeforeReentrant = -1; var reentrantErr: Error?
        ble.onWriteError = { _ in
            capBeforeReentrant = capacityCallbacks
            central.syncWriteError = nil; central.syncWriteErrorAfterWrittenCount = nil
            do { _ = try ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x05, 0x00, 0x01]), nowMs: 3_100) }
            catch { reentrantErr = error }
        }
        let res = runBounded(ble, central) { _ = try ble.sendEncryptedUwpFrame(Data(repeating: 0x66, count: 400), nowMs: 3_050) }
        XCTAssertTrue(res.completed, "Re-entrant onWriteError must not deadlock txWriteLock")
        guard case .coreFailure? = res.error as? BleV2AdapterError else { return XCTFail("Expected coreFailure, got \(String(describing: res.error))") }
        XCTAssertEqual(capBeforeReentrant, 0); XCTAssertEqual(reentrantErr as? BleV2AdapterError, .linkLost)
        XCTAssertEqual(ble.state, .linkLost); XCTAssertEqual(ble.sentChunkCount, sentBeforeMulti + 2); XCTAssertEqual(ble.pendingChunkCount, 0)
    }

    func testDoesNotBurnAesCcmNonceOnQueueFullAndRetriesMidFrameBackpressure() throws {
        let central = PacedAsyncBleCentralClient()
        central.autoAckWrites = false
        let core = StrictNonceBleV2Core()
        core.ciphertextOverheadBytes = 16
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 4)
        try authenticate(ble)
        ble.acknowledgeChunksWritten(2, nowMs: 1_040)

        // 1) Central not ready before encrypt -> throws queueFull WITHOUT burning a TX nonce
        central.canWriteWithoutResponse = false
        let callsBeforeNotReady = core.encryptCalls
        XCTAssertThrowsError(try ble.sendEncryptedUwpFrame(Data(repeating: 0x11, count: 64), nowMs: 2_000)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .queueFull)
        }
        XCTAssertEqual(core.encryptCalls, callsBeforeNotReady, "Must not burn TX nonce when central cannot write")

        // 2) Only 1 pending slot left; 240B plaintext + 16B AES-CCM tag needs 2 chunks -> must fail BEFORE encrypt
        central.canWriteWithoutResponse = true
        _ = try ble.sendEncryptedUwpFrame(Data(repeating: 0x22, count: 500), nowMs: 2_100) // 516B -> 3 chunks pending
        XCTAssertEqual(ble.pendingChunkCount, 3)
        let callsBeforeOverheadReject = core.encryptCalls
        XCTAssertThrowsError(try ble.sendEncryptedUwpFrame(Data(repeating: 0x33, count: 240), nowMs: 2_200)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .queueFull)
        }
        XCTAssertEqual(core.encryptCalls, callsBeforeOverheadReject, "Must reserve AES-CCM overhead before burning TX nonce")

        // 3) Mid-frame backpressure on chunk 2 of a 3-chunk sendEncryptedUwpFrame completes instead of tearing frame
        ble.acknowledgeChunksWritten(3, nowMs: 2_300)
        central.autoAckWrites = true
        central.backpressureEveryN = 7
        let chunksBeforeMid = central.writtenChunks.count
        let sent = try ble.sendEncryptedUwpFrame(Data(repeating: 0x44, count: 550), nowMs: 2_400)
        XCTAssertTrue(central.waitForAllAcks(timeout: 3.0))
        XCTAssertEqual(sent, 3)
        XCTAssertEqual(central.writtenChunks.count - chunksBeforeMid, 3)
        XCTAssertGreaterThan(central.backpressureHits, 0)
    }

    func testFastAsyncConnectStartingHandshakeAndLateReadyAndBufferedReadyReplay() throws {
        // 1) Async connect where onDidBecomeReady fires during connect and callback immediately starts handshake
        let central = PacedAsyncBleCentralClient()
        central.isConnectionAsync = true
        central.fireReadySynchronouslyInConnect = true
        central.syncAckWrites = true
        let ble = BleV2Transport(core: StrictNonceBleV2Core(), central: central)
        let pid = UUID()
        var readyCount = 0
        ble.onReadyForHandshake = { _ in
            readyCount += 1
            _ = try? ble.startHandshake(phoneNonce16: Data(repeating: 0xAB, count: 16), nowMs: 1_050)
        }
        XCTAssertNoThrow(try ble.connect(peripheralId: pid, nowMs: 1_000))
        XCTAssertEqual(ble.state, .step1Sent)
        XCTAssertEqual(readyCount, 1)

        // 2) Late onDidBecomeReady after handshake started must NOT wipe pendingChunkCount or re-trigger handshake
        central.syncAckWrites = false
        central.autoAckWrites = false
        _ = try ble.handleStep2Challenge(
            phoneNonce16: Data(repeating: 0xAB, count: 16), watchNonce16: Data(repeating: 0xBC, count: 16),
            watchHmac32: Data(repeating: 0xCD, count: 32), candidateKeys: [Data(repeating: 0x01, count: 16)], nowMs: 1_100
        )
        _ = try ble.sendStep3Capabilities(phoneName: "iPhone", nowMs: 1_200)
        XCTAssertEqual(ble.pendingChunkCount, 1)
        central.onDidBecomeReady?(pid)
        XCTAssertEqual(ble.pendingChunkCount, 1, "Late onDidBecomeReady must not wipe in-flight chunks")
        XCTAssertEqual(readyCount, 1, "Late onDidBecomeReady must not re-fire onReadyForHandshake")

        // 3) LiveCoreBluetoothCentralClient replays buffered ready callback when attached after discovery
        let liveClient = LiveCoreBluetoothCentralClient(restorationIdentifierForTesting: "vn.navi.test.ready.\(UUID().uuidString)")
        let restoredId = UUID()
        liveClient.bufferReadyPeripheralForTesting(restoredId)
        var directReplay: UUID?
        liveClient.onDidBecomeReady = { directReplay = $0 }
        XCTAssertEqual(directReplay, restoredId, "Buffered ready peripheral must replay when onDidBecomeReady attaches")
        directReplay = nil
        liveClient.bufferReadyPeripheralForTesting(restoredId)
        XCTAssertNil(directReplay, "Duplicate ready notification for same peripheral must be idempotent")

        let restoredClient = LiveCoreBluetoothCentralClient(restorationIdentifierForTesting: "vn.navi.test.r2.\(UUID().uuidString)")
        let restoredId2 = UUID()
        _ = restoredClient.applyRestoredConnectionStates([(id: restoredId2, isConnected: true)])
        restoredClient.bufferReadyPeripheralForTesting(restoredId2)
        let restoredBle = BleV2Transport(core: StrictNonceBleV2Core(), central: restoredClient)
        XCTAssertEqual(restoredBle.activePeripheralId, restoredId2)
        XCTAssertEqual(restoredBle.state, .connected)
    }

    func testMiFitnessSqliteAuthKeyPromotedOverEarlierFallbackDuplicateAlongsideMaskedRow() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mi_tier_\(UUID().uuidString)")
        let src = root.appendingPathComponent("src")
        let sandbox = root.appendingPathComponent("sandbox")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        XCTAssertEqual(sqlite3_open(src.appendingPathComponent("manifest.sqlite").path, &db), SQLITE_OK)
        let sql = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE audit_log (msg TEXT);
        INSERT INTO audit_log VALUES ('noise 11111111111111111111111111111111 and aabbccddeeff00112233445566778899');
        CREATE TABLE devices (id INT, auth_key TEXT);
        INSERT INTO devices VALUES (1, '****masked****');
        INSERT INTO devices VALUES (2, 'aabbccddeeff00112233445566778899');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let keys = try MiFitnessSqlitePicker().importAndExtractAuthKeys(from: src, sandboxRoot: sandbox)
        XCTAssertEqual(keys.first, Data([0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99]))
        XCTAssertEqual(keys.count, 2)
    }

    func testSustainedMidFrameBackpressureExitsBoundedWindowAndReleasesUnwrittenPendingChunks() throws {
        let central = PacedAsyncBleCentralClient()
        central.autoAckWrites = false
        let core = StrictNonceBleV2Core()
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 4)
        try authenticate(ble)
        ble.acknowledgeChunksWritten(2, nowMs: 1_040)
        XCTAssertEqual(ble.pendingChunkCount, 0)

        let chunksBefore = central.writtenChunks.count, sentBefore = ble.sentChunkCount
        central.stallAfterWrittenCount = chunksBefore + 1
        let stall = runBounded(ble, central) { _ = try ble.sendEncryptedUwpFrame(Data(repeating: 0x77, count: 550), nowMs: 2_000) }
        XCTAssertTrue(stall.completed, "Sustained mid-frame backpressure must not livelock")
        guard stall.completed else { return }
        XCTAssertEqual(stall.error as? BleV2AdapterError, .queueFull)
        XCTAssertGreaterThanOrEqual(stall.elapsedMs, 200); XCTAssertLessThan(stall.elapsedMs, 1_500)
        XCTAssertEqual(central.writtenChunks.count - chunksBefore, 1); XCTAssertGreaterThan(central.backpressureHits, 1)
        XCTAssertEqual(ble.sentChunkCount - sentBefore, 1); XCTAssertEqual(ble.pendingChunkCount, 1); XCTAssertEqual(ble.state, .linkLost)

        // Verify txWriteLock released, desynced send blocked with .linkLost, and re-handshake recovers cleanly.
        ble.acknowledgeChunksWritten(1, nowMs: 2_300)
        central.stallAfterWrittenCount = nil; central.canWriteWithoutResponse = true; central.syncAckWrites = true
        XCTAssertThrowsError(try ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x04, 0x00, 0x07]), nowMs: 2_350)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .linkLost)
        }
        try authenticate(ble, nowMs: 2_360)
        XCTAssertEqual(try ble.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x04, 0x00, 0x07]), nowMs: 2_400), 1)
        XCTAssertEqual(ble.pendingChunkCount, 0)

        // Spurious ready storm (ready == true on every failed chunk 2) exits bounded without CPU spin or false capacity.
        var falseCap = 0; ble.onWriteCapacityAvailable = { falseCap += 1 }
        let stormChunks = central.writtenChunks.count, stormSent = ble.sentChunkCount, stormHits0 = central.backpressureHits
        central.stallAfterWrittenCount = stormChunks + 1; central.spuriousReadyOnQueueFull = true
        let storm = runBounded(ble, central) { _ = try ble.sendEncryptedUwpFrame(Data(repeating: 0x88, count: 550), nowMs: 2_500) }
        XCTAssertTrue(storm.completed, "Spurious ready storm past deadline must not spin infinitely")
        guard storm.completed else { return }
        let stormHits = central.backpressureHits - stormHits0
        XCTAssertEqual(storm.error as? BleV2AdapterError, .queueFull)
        XCTAssertGreaterThanOrEqual(storm.elapsedMs, 200); XCTAssertLessThan(storm.elapsedMs, 1_500)
        XCTAssertGreaterThan(stormHits, 1); XCTAssertLessThan(stormHits, 150)
        XCTAssertEqual(falseCap, 0); XCTAssertEqual(ble.state, .linkLost)
        XCTAssertEqual(ble.sentChunkCount - stormSent, 1); XCTAssertEqual(ble.pendingChunkCount, 0)
    }
}
