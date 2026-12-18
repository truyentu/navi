import Foundation
import SQLite3
import XCTest
@testable import NaviApp
import NaviCoreStub
@testable import XiaomiIosBleV2

private final class ReentrantBleCentralClient: BleCentralClientProtocol {
    private let lock = NSLock()
    var isBluetoothPoweredOn = true
    var restorationIdentifier = BleV2Constants.restorationIdentifier
    var maxWriteValueLength = 244
    var onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)?
    var onDidBecomeReady: ((UUID) -> Void)?
    var onDidReceiveNotify005F: ((Data) -> Void)?
    var onDidCompleteWrite005E: ((Int, Error?) -> Void)?
    var onReadyToWrite005E: (() -> Void)?
    var onDidRestorePeripherals: (([UUID]) -> Void)?
    var onDidDisconnect: ((UUID, Error?) -> Void)?
    var connectError: Error?
    var fireSyncDisconnectOnCancel = false
    private var _connectedPeripheralId: UUID?
    private var _writtenChunks: [Data] = []
    private var _cancelCalls: [UUID] = []

    var connectedPeripheralId: UUID? { lock.lock(); defer { lock.unlock() }; return _connectedPeripheralId }
    var writtenChunksCount: Int { lock.lock(); defer { lock.unlock() }; return _writtenChunks.count }
    var cancelCalls: [UUID] { lock.lock(); defer { lock.unlock() }; return _cancelCalls }

    func startScanningForFE95() {}

    func connect(peripheralId: UUID) throws {
        if let err = connectError { throw err }
        lock.lock(); _connectedPeripheralId = peripheralId; lock.unlock()
    }

    func writeChunkTo005E(_ chunk: Data) throws {
        lock.lock(); _writtenChunks.append(chunk); lock.unlock()
    }

    func cancelPeripheralConnection(peripheralId: UUID) {
        lock.lock()
        _cancelCalls.append(peripheralId)
        if _connectedPeripheralId == peripheralId { _connectedPeripheralId = nil }
        let shouldFire = fireSyncDisconnectOnCancel
        let cb = onDidDisconnect
        lock.unlock()
        if shouldFire { cb?(peripheralId, nil) }
    }
}

private final class NoOpMassTransport: RpkMassTransportProtocol {
    func sendMassPrepare(targetId: String, byteCount: Int, sha256Hex: String, nowMs: UInt64) throws -> Bool { true }
    func sendMassChunk(_ chunk: Data, sequence: Int, nowMs: UInt64) throws {}
    func sendMassCommit(targetId: String, sha256Hex: String, nowMs: UInt64) throws -> Bool { true }
    func sendMassUninstall(packageId: String, nowMs: UInt64) throws -> Bool { true }
}

final class XiaomiAdapterHardeningTests: XCTestCase {
    private func makeSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-hardening-ble",
            deviceProfileJson: #"{"model_id":"xiaomi.band9pro"}"#
        ))
    }

    private func authenticate(_ transport: BleV2Transport, pid: UUID, nowMs: UInt64 = 1_000) throws {
        try transport.connect(peripheralId: pid, nowMs: nowMs)
        let n = Data(repeating: 0xAA, count: 16)
        _ = try transport.startHandshake(phoneNonce16: n, nowMs: nowMs + 10)
        _ = try transport.handleStep2Challenge(
            phoneNonce16: n, watchNonce16: Data(repeating: 0xBB, count: 16),
            watchHmac32: Data(repeating: 0xCC, count: 32), candidateKeys: [Data(repeating: 0x11, count: 16)],
            nowMs: nowMs + 20
        )
        _ = try transport.sendStep3Capabilities(phoneName: "iPhone", nowMs: nowMs + 30)
        transport.acknowledgeChunksWritten(2, nowMs: nowMs + 30)
    }

    func testReentrantDisconnectOnAutoYieldDoesNotDeadlockAndPreservesYieldedState() throws {
        let session = try makeSession()
        let central = ReentrantBleCentralClient()
        central.fireSyncDisconnectOnCancel = true
        let transport = BleV2Transport(core: NaviCoreBleV2Delegate(session: session), central: central)
        let pid = UUID()
        try authenticate(transport, pid: pid, nowMs: 1_000)

        _ = try session.startTrip(routeIndex: 0)
        session.pushSensorSample(sample: SensorSample(
            timestampMs: 2_000, lat: 10.7769, lon: 106.7009, accuracyM: 5,
            dopplerSpeedMps: 8, bearingDeg: 0, accelVar: 0.1, gyroNorm: 0.1, pressureHpa: 1012
        ))
        session.stopTrip()

        // Synchronous onDidDisconnect inside cancelPeripheralConnection MUST NOT deadlock or flip state
        XCTAssertTrue(transport.evaluateAutoYield(nowMs: 32_000))
        XCTAssertEqual(transport.state, .yieldedToCompanion)
        XCTAssertNil(transport.activePeripheralId)
        XCTAssertNil(transport.matchedCandidateIndex)
        XCTAssertEqual(central.cancelCalls, [pid])
    }

    func testIncoming005FNotifyAdvancesWatchdogAndFailedReconnectResetsState() throws {
        let session = try makeSession()
        let central = ReentrantBleCentralClient()
        var currentMs: UInt64 = 1_000
        let transport = BleV2Transport(
            core: NaviCoreBleV2Delegate(session: session),
            central: central,
            nowMsProvider: { currentMs }
        )
        let pid = UUID()
        try authenticate(transport, pid: pid, nowMs: 1_000)
        XCTAssertEqual(transport.matchedCandidateIndex, 0)

        // Incoming 005F notification at t=8_000 ms must advance watchdog clock via nowMsProvider
        currentMs = 8_000
        let watchFrame = try encodeUwpFrame(
            frame: UwpFrame(msgType: 0x05, seq: 1, flags: 0, payload: Data([1, 0, 10, 0, 0, 0, 0, 88, 50]))
        )
        central.onDidReceiveNotify005F?(watchFrame)
        XCTAssertEqual(transport.lastWatchActivityMs, 8_000)
        XCTAssertNoThrow(try transport.checkLinkWatchdog(nowMs: 14_000))
        XCTAssertThrowsError(try transport.checkLinkWatchdog(nowMs: 18_001)) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .linkLost)
        }

        // Link lost must block starting a fresh handshake until reconnected
        XCTAssertThrowsError(try transport.startHandshake(phoneNonce16: Data(repeating: 0xAB, count: 16), nowMs: 18_100)) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .notConnected)
        }

        // Failed reconnect must clear stale activePeripheralId and matchedCandidateIndex
        central.connectError = BleV2AdapterError.sessionHeldByCompanion
        XCTAssertThrowsError(try transport.connect(peripheralId: UUID(), nowMs: 19_000))
        XCTAssertEqual(transport.state, .disconnected)
        XCTAssertNil(transport.activePeripheralId)
        XCTAssertNil(transport.matchedCandidateIndex)
    }

    func testConcurrentBleTransportReadsWritesAndNotifiesAreThreadSafe() throws {
        let session = try makeSession()
        let central = ReentrantBleCentralClient()
        let transport = BleV2Transport(core: NaviCoreBleV2Delegate(session: session), central: central, maxPendingChunks: 512)
        try authenticate(transport, pid: UUID(), nowMs: 1_000)

        let payload = Data(repeating: 0x33, count: 64)
        let notifyFrame = try encodeUwpFrame(
            frame: UwpFrame(msgType: 0x05, seq: 2, flags: 0, payload: Data([1, 0, 10, 0, 0, 0, 0, 90, 48]))
        )
        DispatchQueue.concurrentPerform(iterations: 120) { i in
            let ts = UInt64(2_000 + i * 10)
            if i % 3 == 0 {
                if let sent = try? transport.sendEncryptedUwpFrame(payload, nowMs: ts) {
                    transport.acknowledgeChunksWritten(sent, nowMs: ts)
                }
            } else if i % 3 == 1 {
                _ = try? transport.handleIncomingNotify005F(notifyFrame, nowMs: ts)
            } else {
                _ = transport.state
                _ = transport.pendingChunkCount
                _ = try? transport.checkLinkWatchdog(nowMs: ts)
            }
        }
        XCTAssertEqual(transport.state, .authenticated)
        XCTAssertGreaterThan(central.writtenChunksCount, 30)
    }

    func testMiFitnessSqliteMaskedContextBlobKeyAndCorruptDbRejection() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mi_hardening_\(UUID().uuidString)")
        let sandbox = root.appendingPathComponent("sandbox")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let picker = MiFitnessSqlitePicker()

        // 1) Masked auth_key alongside unrelated 32-hex column MUST still throw authKeyMasked
        let maskedDir = root.appendingPathComponent("masked_with_noise")
        try fm.createDirectory(at: maskedDir, withIntermediateDirectories: true)
        var db1: OpaquePointer?
        defer { if let db1 { sqlite3_close(db1) } }
        XCTAssertEqual(sqlite3_open(maskedDir.appendingPathComponent("manifest.sqlite").path, &db1), SQLITE_OK)
        let sql1 = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE sync_meta (sync_hash TEXT);
        INSERT INTO sync_meta VALUES ('a1b2c3d4e5f60718293a4b5c6d7e8f90');
        CREATE TABLE devices (id INT, auth_key TEXT);
        INSERT INTO devices VALUES (1, '****masked****');
        """
        XCTAssertEqual(sqlite3_exec(db1, sql1, nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try picker.importAndExtractAuthKeys(from: maskedDir, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .authKeyMasked)
        }
        sqlite3_close(db1); db1 = nil

        // 2) 16-byte BLOB in auth_key column MUST be extracted cleanly
        let blobDir = root.appendingPathComponent("blob_key")
        try fm.createDirectory(at: blobDir, withIntermediateDirectories: true)
        var db2: OpaquePointer?
        defer { if let db2 { sqlite3_close(db2) } }
        XCTAssertEqual(sqlite3_open(blobDir.appendingPathComponent("manifest.sqlite").path, &db2), SQLITE_OK)
        let sql2 = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE devices (id INT, auth_key BLOB);
        INSERT INTO devices VALUES (1, X'00112233445566778899AABBCCDDEEFF');
        """
        XCTAssertEqual(sqlite3_exec(db2, sql2, nil, nil, nil), SQLITE_OK)
        let blobKeys = try picker.importAndExtractAuthKeys(from: blobDir, sandboxRoot: sandbox)
        XCTAssertEqual(blobKeys.count, 1)
        XCTAssertEqual(blobKeys[0], Data([0x00, 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88, 0x99, 0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]))
        sqlite3_close(db2); db2 = nil

        // 3) Unrelated notes containing "****" without auth columns MUST NOT false-positive as authKeyMasked
        let notesDir = root.appendingPathComponent("notes_only")
        try fm.createDirectory(at: notesDir, withIntermediateDirectories: true)
        var db3: OpaquePointer?
        defer { if let db3 { sqlite3_close(db3) } }
        XCTAssertEqual(sqlite3_open(notesDir.appendingPathComponent("manifest.sqlite").path, &db3), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db3, "PRAGMA journal_mode=WAL; CREATE TABLE notes (body TEXT); INSERT INTO notes VALUES ('****');", nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try picker.importAndExtractAuthKeys(from: notesDir, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .noCandidateKeysFound)
        }
        sqlite3_close(db3); db3 = nil

        // 4) Valid 16-byte SQLite header with corrupt body MUST fail with sqliteOpenFailed
        let corruptDir = root.appendingPathComponent("corrupt_body")
        try fm.createDirectory(at: corruptDir, withIntermediateDirectories: true)
        try (Data("SQLite format 3\0".utf8) + Data(repeating: 0xFF, count: 256)).write(to: corruptDir.appendingPathComponent("manifest.sqlite"))
        try Data([0x00]).write(to: corruptDir.appendingPathComponent("manifest.sqlite-wal"))
        try Data([0x00]).write(to: corruptDir.appendingPathComponent("manifest.sqlite-shm"))
        XCTAssertThrowsError(try picker.importAndExtractAuthKeys(from: corruptDir, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .sqliteOpenFailed)
        }
    }

    func testRpkOfflineInstallerRejectsRemoteFileHostPercentTraversalNonZipAndBadPackageId() throws {
        let installer = RpkOfflineInstaller()
        let transport = NoOpMassTransport()
        let okPreflight = WatchDevicePreflight(batteryPct: 80, freeStorageBytes: 10_000_000)

        for bad in ["file://evil.example.com/capsule.rpk", "file:///tmp/%2e%2e/capsule.rpk"] {
            let url = try XCTUnwrap(URL(string: bad))
            XCTAssertThrowsError(try installer.validateOfflineOnlyURL(url)) { err in
                XCTAssertEqual(err as? RpkOfflineInstallError, .remoteDownloadForbidden)
            }
        }

        // Non-ZIP payload even with matching SHA-256 must be rejected
        let rawFile = FileManager.default.temporaryDirectory.appendingPathComponent("nonzip_\(UUID().uuidString).rpk")
        let nonZipData = Data("NOT_A_ZIP_ARCHIVE".utf8)
        try nonZipData.write(to: rawFile)
        defer { try? FileManager.default.removeItem(at: rawFile) }
        let digest = RpkOfflineInstaller.sha256Hex(of: nonZipData)
        XCTAssertThrowsError(try installer.installFromURL(
            rawFile, target: .capsule, expectedSha256: digest,
            preflight: okPreflight, transport: transport, nowMs: 1_000
        )) { err in
            XCTAssertEqual(err as? RpkOfflineInstallError, .checksumMismatch)
        }

        // Protocol-injection packageId must be rejected
        for badPkg in ["vn.navi:evil\nCMD", "vn.navi..bad", "bad package id"] {
            XCTAssertThrowsError(try installer.uninstall(packageId: badPkg, transport: transport, nowMs: 1_000)) { err in
                XCTAssertEqual(err as? RpkOfflineInstallError, .invalidPackageId)
            }
        }
    }
}
