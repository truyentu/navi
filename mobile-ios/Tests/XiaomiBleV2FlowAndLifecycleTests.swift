import Foundation
import SQLite3
import XCTest
@testable import NaviApp
import NaviCoreStub
@testable import XiaomiIosBleV2

final class XiaomiBleV2FlowAndLifecycleTests: XCTestCase {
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

    func testLarge72KBRpkInstallOver300ChunksWithBleV2BackpressureAndAsyncWriteAck() throws {
        let central = PacedAsyncBleCentralClient()
        central.autoAckWrites = true
        central.backpressureEveryN = 11
        let core = StrictNonceBleV2Core()
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 16)
        try authenticate(ble)

        // Generate 72 KB valid ZIP-magic RPK payload (73_728 B -> 308 mass chunks + PREP + COMMIT = 310 chunks)
        let tmpRpk = FileManager.default.temporaryDirectory.appendingPathComponent("large72kb_\(UUID().uuidString).rpk")
        var payload = Data([0x50, 0x4B, 0x03, 0x04])
        payload.append(Data(repeating: 0x5A, count: 72 * 1024 - 4))
        try payload.write(to: tmpRpk)
        defer { try? FileManager.default.removeItem(at: tmpRpk) }

        let digest = RpkOfflineInstaller.sha256Hex(of: payload)
        let installer = RpkOfflineInstaller()
        let massAdapter = BleV2MassTransportAdapter(transport: ble, writeTimeoutMs: 5_000)
        let receipt = try installer.installFromURL(
            tmpRpk, target: .bandPro, expectedSha256: digest,
            preflight: WatchDevicePreflight(batteryPct: 85, freeStorageBytes: 12_000_000),
            transport: massAdapter, nowMs: 2_000
        )
        XCTAssertTrue(central.waitForAllAcks(timeout: 5.0))
        XCTAssertEqual(receipt.bytesTransferred, 72 * 1024)
        XCTAssertGreaterThanOrEqual(receipt.chunksSent, 300)
        XCTAssertGreaterThanOrEqual(central.writtenChunks.count, 310)
        XCTAssertGreaterThan(central.backpressureHits, 0, "Must exercise real backpressure pacing")
        XCTAssertEqual(ble.pendingChunkCount, 0)

        // Negative: stalled ACK must fail with queueFull after writeTimeoutMs instead of deadlocking
        central.autoAckWrites = false
        central.backpressureEveryN = 0
        let tightAdapter = BleV2MassTransportAdapter(transport: ble, writeTimeoutMs: 120)
        XCTAssertThrowsError(try installer.installFromURL(
            tmpRpk, target: .bandPro, expectedSha256: digest,
            preflight: WatchDevicePreflight(batteryPct: 85, freeStorageBytes: 12_000_000),
            transport: tightAdapter, nowMs: 9_000
        )) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .queueFull)
        }
    }

    func testAsyncCoreBluetoothLifecycleDiscoveryFailToConnectAndStep2RawNotify005F() throws {
        var fakeNowMs: UInt64 = 1_000
        let central = PacedAsyncBleCentralClient()
        central.isConnectionAsync = true
        central.syncAckWrites = true
        let core = StrictNonceBleV2Core()
        let ble = BleV2Transport(core: core, central: central, nowMsProvider: { fakeNowMs })
        let pid = UUID()

        var discoveredId: UUID?
        var readyId: UUID?
        var rawHandshakeFrame: Data?
        var decryptedUwpFrame: Data?
        ble.onPeripheralDiscovered = { id, _, _ in discoveredId = id }
        ble.onReadyForHandshake = { readyId = $0 }
        ble.onHandshakeNotify005F = { rawHandshakeFrame = $0 }
        ble.onDecryptedUwpFrame = { decryptedUwpFrame = $0 }

        central.onDidDiscoverPeripheral?(pid, "Xiaomi Band 9 Pro", -54)
        XCTAssertEqual(discoveredId, pid)

        // Async connect stays .connecting until onDidBecomeReady; startHandshake rejected while connecting
        try ble.connect(peripheralId: pid, nowMs: 1_000)
        XCTAssertEqual(ble.state, .connecting)
        XCTAssertEqual(ble.connectingPeripheralId, pid)
        XCTAssertNil(ble.activePeripheralId)
        XCTAssertThrowsError(try ble.startHandshake(phoneNonce16: Data(repeating: 1, count: 16), nowMs: 1_100))

        // Mid-connect didFailToConnect / disconnect resets .connecting -> .disconnected cleanly
        central.onDidDisconnect?(pid, nil)
        XCTAssertEqual(ble.state, .disconnected)
        XCTAssertNil(ble.connectingPeripheralId)

        // Reconnect and fire onDidBecomeReady -> .connected
        try ble.connect(peripheralId: pid, nowMs: 1_200)
        fakeNowMs = 1_300
        central.onDidBecomeReady?(pid)
        XCTAssertEqual(ble.state, .connected)
        XCTAssertEqual(ble.activePeripheralId, pid)
        XCTAssertNil(ble.connectingPeripheralId)
        XCTAssertEqual(readyId, pid)

        // Step 1 -> Step 2 raw unencrypted 005F notify MUST bypass bleV2DecryptFrame & advance activity clock
        let nonce = Data(repeating: 0xAA, count: 16)
        _ = try ble.startHandshake(phoneNonce16: nonce, nowMs: 1_400)
        fakeNowMs = 1_800
        let rawStep2 = Data([0x02, 0x10]) + Data(repeating: 0xBB, count: 48)
        central.onDidReceiveNotify005F?(rawStep2)
        XCTAssertEqual(core.decryptCalls, 0, "Step-2 challenge must not be passed to bleV2DecryptFrame")
        XCTAssertEqual(rawHandshakeFrame, rawStep2)
        XCTAssertEqual(ble.lastWatchActivityMs, 1_800)

        // Authenticate then verify 005F routes through bleV2DecryptFrame
        _ = try ble.handleStep2Challenge(
            phoneNonce16: nonce, watchNonce16: Data(repeating: 0xBB, count: 16),
            watchHmac32: Data(repeating: 0xCC, count: 32), candidateKeys: [Data(repeating: 0x11, count: 16)],
            nowMs: 1_900
        )
        _ = try ble.sendStep3Capabilities(phoneName: "iPhone", nowMs: 2_000)
        fakeNowMs = 2_200
        let encUwp = Data([0xA1, 0x05, 0x01, 0x00, 0x42])
        central.onDidReceiveNotify005F?(encUwp)
        XCTAssertEqual(core.decryptCalls, 1)
        XCTAssertEqual(decryptedUwpFrame, encUwp)
    }

    func testWillRestoreStateFiltersConnectedPrimaryAndReplaysBufferedCallback() throws {
        let client = LiveCoreBluetoothCentralClient(restorationIdentifierForTesting: "vn.navi.test.restore.\(UUID().uuidString)")
        let disconnectedId = UUID()
        let primaryConnectedId = UUID()
        let secondaryConnectedId = UUID()

        // Simulate willRestoreState firing BEFORE BleV2Transport binds onDidRestorePeripherals
        let filtered = client.applyRestoredConnectionStates([
            (id: disconnectedId, isConnected: false),
            (id: primaryConnectedId, isConnected: true),
            (id: secondaryConnectedId, isConnected: true)
        ])
        XCTAssertEqual(filtered, [primaryConnectedId, secondaryConnectedId])

        let ble = BleV2Transport(core: StrictNonceBleV2Core(), central: client)
        XCTAssertEqual(ble.state, .connected)
        XCTAssertEqual(ble.activePeripheralId, primaryConnectedId)
    }

    func testConcurrentMultiChunkTxPreservesChunkContiguityAndAesCcmNonceOrder() throws {
        let central = PacedAsyncBleCentralClient()
        central.syncAckWrites = true
        central.yieldDuringWrite = true
        let core = StrictNonceBleV2Core()
        core.emitTaggedThreeChunkFrame = true
        let ble = BleV2Transport(core: core, central: central, maxPendingChunks: 32)
        try authenticate(ble)
        let baselineChunks = central.writtenChunks.count

        DispatchQueue.concurrentPerform(iterations: 40) { i in
            _ = try? ble.sendEncryptedUwpFrame(Data([UInt8(i & 0xFF)]), nowMs: UInt64(2_000 + i))
        }
        let txChunks = Array(central.writtenChunks.dropFirst(baselineChunks))
        XCTAssertEqual(txChunks.count, 120)
        for frameIdx in 0..<40 {
            let expectedNonce = UInt16(frameIdx + 1)
            for chunkIdx in 0..<3 {
                let c = txChunks[frameIdx * 3 + chunkIdx]
                let nonce = (UInt16(c[0]) << 8) | UInt16(c[1])
                XCTAssertEqual(nonce, expectedNonce, "Chunks interleaved or AES-CCM nonce out of order at frame \(frameIdx)")
                XCTAssertEqual(c[2], UInt8(chunkIdx))
            }
        }
    }

    func testMiFitnessAuthMaskPrioritizedOverStructuredNoiseAndMonotonicClockPositive() throws {
        XCTAssertGreaterThan(BleV2Transport.monotonicNowMs(), 0)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mi_prio_\(UUID().uuidString)")
        let src = root.appendingPathComponent("src")
        let sandbox = root.appendingPathComponent("sandbox")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        XCTAssertEqual(sqlite3_open(src.appendingPathComponent("manifest.sqlite").path, &db), SQLITE_OK)
        let sql = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE devices (id INT, auth_key TEXT, detail TEXT);
        INSERT INTO devices VALUES (1, '****masked****', '{"trace_id":"a1b2c3d4e5f60718293a4b5c6d7e8f90"}');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try MiFitnessSqlitePicker().importAndExtractAuthKeys(from: src, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .authKeyMasked)
        }
    }
}
