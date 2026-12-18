import Foundation
import SQLite3
import XCTest
@testable import NaviApp
import NaviCoreStub
@testable import XiaomiIosBleV2

private final class MockRpkMassTransport: RpkMassTransportProtocol {
    var prepareAck = true
    var commitAck = true
    var uninstallAck = true
    var prepareCalls = 0
    var chunksReceived: [Data] = []
    var commitCalls = 0
    var uninstallCalls: [String] = []

    func sendMassPrepare(targetId: String, byteCount: Int, sha256Hex: String, nowMs: UInt64) throws -> Bool {
        prepareCalls += 1
        return prepareAck
    }
    func sendMassChunk(_ chunk: Data, sequence: Int, nowMs: UInt64) throws { chunksReceived.append(chunk) }
    func sendMassCommit(targetId: String, sha256Hex: String, nowMs: UInt64) throws -> Bool {
        commitCalls += 1
        return commitAck
    }
    func sendMassUninstall(packageId: String, nowMs: UInt64) throws -> Bool {
        uninstallCalls.append(packageId)
        return uninstallAck
    }
}

final class XiaomiSqliteAndRpkTests: XCTestCase {
    func testMiFitnessSqlitePickerCopiesWalShmAtomicallyAndRejectsMissingSidecars() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mi_fitness_test_\(UUID().uuidString)")
        let srcDir = root.appendingPathComponent("src")
        let sandbox = root.appendingPathComponent("sandbox")
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let dbURL = srcDir.appendingPathComponent("manifest.sqlite")
        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        XCTAssertEqual(sqlite3_open(dbURL.path, &db), SQLITE_OK)
        let setupSql = """
        PRAGMA journal_mode=WAL;
        CREATE TABLE devices (id INT, auth_key TEXT);
        INSERT INTO devices VALUES (1, '00112233445566778899aabbccddeeff');
        """
        XCTAssertEqual(sqlite3_exec(db, setupSql, nil, nil, nil), SQLITE_OK)

        let picker = MiFitnessSqlitePicker()
        let copied = try picker.copySynchronizedBundle(from: srcDir, to: sandbox)
        XCTAssertTrue(fm.fileExists(atPath: copied.manifestURL.path))
        XCTAssertTrue(fm.fileExists(atPath: copied.walURL.path))
        XCTAssertTrue(fm.fileExists(atPath: copied.shmURL.path))
        let keys = try picker.extractCandidateAuthKeys(from: copied)
        XCTAssertEqual(keys.count, 1)
        XCTAssertEqual(keys[0].count, 16)
        picker.cleanupSandbox(copied)
        XCTAssertFalse(fm.fileExists(atPath: copied.sandboxDirectory.path))

        // Masked authKey -> BLE_AUTH_KEY_MASKED
        XCTAssertEqual(sqlite3_exec(db, "UPDATE devices SET auth_key = '****masked****';", nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try picker.importAndExtractAuthKeys(from: srcDir, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .authKeyMasked)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleAuthKeyMasked.rawValue)
        }
        sqlite3_close(db)
        db = nil

        // Negative: missing -wal
        let missingWalDir = root.appendingPathComponent("missing_wal")
        try fm.createDirectory(at: missingWalDir, withIntermediateDirectories: true)
        try fm.copyItem(at: dbURL, to: missingWalDir.appendingPathComponent("manifest.sqlite"))
        try Data([0x01, 0x02]).write(to: missingWalDir.appendingPathComponent("manifest.sqlite-shm"))
        XCTAssertThrowsError(try picker.copySynchronizedBundle(from: missingWalDir, to: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .missingWalCompanion)
        }

        // Negative: missing -shm
        let missingShmDir = root.appendingPathComponent("missing_shm")
        try fm.createDirectory(at: missingShmDir, withIntermediateDirectories: true)
        try fm.copyItem(at: dbURL, to: missingShmDir.appendingPathComponent("manifest.sqlite"))
        try Data([0x01, 0x02]).write(to: missingShmDir.appendingPathComponent("manifest.sqlite-wal"))
        XCTAssertThrowsError(try picker.copySynchronizedBundle(from: missingShmDir, to: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .missingShmCompanion)
        }

        // Negative: corrupted non-SQLite header
        let badHeaderDir = root.appendingPathComponent("bad_header")
        try fm.createDirectory(at: badHeaderDir, withIntermediateDirectories: true)
        try Data("NOT_A_SQLITE_FILE".utf8).write(to: badHeaderDir.appendingPathComponent("manifest.sqlite"))
        try Data([0x01]).write(to: badHeaderDir.appendingPathComponent("manifest.sqlite-wal"))
        try Data([0x01]).write(to: badHeaderDir.appendingPathComponent("manifest.sqlite-shm"))
        XCTAssertThrowsError(try picker.copySynchronizedBundle(from: badHeaderDir, to: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .invalidSqliteHeader)
        }
    }

    func testRpkOfflineInstallerEnforcesApple252PreflightChecksumAndInstallUninstall() throws {
        let installer = RpkOfflineInstaller()
        let transport = MockRpkMassTransport()

        // Apple 2.5.2: forbid any remote download URL or traversal path
        for bad in ["https://cdn.navi.vn/capsule.rpk", "http://127.0.0.1:8089/band-pro.rpk", "ftp://files.local/a.rpk", "file:///tmp/../capsule.rpk"] {
            let url = try XCTUnwrap(URL(string: bad))
            XCTAssertThrowsError(try installer.installFromURL(
                url, target: .capsule, expectedSha256: String(repeating: "0", count: 64),
                preflight: WatchDevicePreflight(batteryPct: 80, freeStorageBytes: 10_000_000),
                transport: transport, nowMs: 1_000
            )) { err in
                XCTAssertEqual(err as? RpkOfflineInstallError, .remoteDownloadForbidden)
            }
        }
        XCTAssertEqual(transport.prepareCalls, 0)

        // Pre-flight negative: battery < 15% and storage < 5 MB
        XCTAssertThrowsError(try installer.installEmbedded(
            target: .capsule, preflight: WatchDevicePreflight(batteryPct: 14, freeStorageBytes: 10_000_000),
            transport: transport, nowMs: 1_000
        )) { err in
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.watchBatteryLow.rawValue)
        }
        XCTAssertThrowsError(try installer.installEmbedded(
            target: .bandPro, preflight: WatchDevicePreflight(batteryPct: 15, freeStorageBytes: 5 * 1024 * 1024 - 1),
            transport: transport, nowMs: 1_000
        )) { err in
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.watchStorageLow.rawValue)
        }

        // Checksum mismatch on tampered local file
        let tmpFile = FileManager.default.temporaryDirectory.appendingPathComponent("tampered_\(UUID().uuidString).rpk")
        try Data("tampered".utf8).write(to: tmpFile)
        defer { try? FileManager.default.removeItem(at: tmpFile) }
        XCTAssertThrowsError(try installer.installFromURL(
            tmpFile, target: .capsule, expectedSha256: String(repeating: "f", count: 64),
            preflight: WatchDevicePreflight(batteryPct: 50, freeStorageBytes: 8_000_000),
            transport: transport, nowMs: 1_500
        )) { err in
            XCTAssertEqual(err as? RpkOfflineInstallError, .checksumMismatch)
        }

        // Prepare timeout -> BLE_INSTALL_PREPARE_TIMEOUT
        transport.prepareAck = false
        XCTAssertThrowsError(try installer.installEmbedded(
            target: .capsule, preflight: WatchDevicePreflight(batteryPct: 15, freeStorageBytes: 5 * 1024 * 1024),
            transport: transport, nowMs: 2_000
        )) { err in
            XCTAssertEqual(err as? RpkOfflineInstallError, .prepareTimeout)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleInstallPrepareTimeout.rawValue)
        }

        // Positive offline embedded install & uninstall + failure mapping
        transport.prepareAck = true
        var lastProgress = 0.0
        let receipt = try installer.installEmbedded(
            target: .bandPro, preflight: WatchDevicePreflight(batteryPct: 15, freeStorageBytes: 5 * 1024 * 1024),
            transport: transport, nowMs: 3_000, onProgress: { lastProgress = $0 }
        )
        XCTAssertEqual(receipt.target, .bandPro)
        XCTAssertEqual(lastProgress, 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(receipt.bytesTransferred, 0)
        XCTAssertEqual(receipt.sha256Hex, RpkOfflineInstaller.pinnedSha256ByTarget[.bandPro])

        let capsuleReceipt = try installer.installEmbedded(
            target: .capsule, preflight: WatchDevicePreflight(batteryPct: 90, freeStorageBytes: 12_000_000),
            transport: transport, nowMs: 3_500
        )
        XCTAssertEqual(capsuleReceipt.sha256Hex, RpkOfflineInstaller.pinnedSha256ByTarget[.capsule])

        let uninst = try installer.uninstall(packageId: "vn.navi.watch.bandpro", transport: transport, nowMs: 4_000)
        XCTAssertTrue(uninst.verified)

        transport.uninstallAck = false
        XCTAssertThrowsError(try installer.uninstall(packageId: "vn.navi.watch.bandpro", transport: transport, nowMs: 5_000)) { err in
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.watchUninstallFailed.rawValue)
        }

        // End-to-end BleV2MassTransportAdapter over authenticated BleV2Transport
        let core = try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089", deviceToken: "mass-e2e", deviceProfileJson: #"{"model_id":"xiaomi.band9"}"#
        ))
        let central = MockBleCentralClient()
        let ble = BleV2Transport(core: NaviCoreBleV2Delegate(session: core), central: central)
        try ble.connect(peripheralId: UUID(), nowMs: 100)
        let n = Data(repeating: 0x55, count: 16)
        _ = try ble.startHandshake(phoneNonce16: n, nowMs: 200)
        _ = try ble.handleStep2Challenge(
            phoneNonce16: n, watchNonce16: Data(repeating: 0x66, count: 16),
            watchHmac32: Data(repeating: 0x77, count: 32), candidateKeys: [Data(repeating: 0x88, count: 16)], nowMs: 300
        )
        _ = try ble.sendStep3Capabilities(phoneName: "iPhone", nowMs: 400)
        let massAdapter = BleV2MassTransportAdapter(transport: ble)
        let liveReceipt = try installer.installEmbedded(
            target: .capsule, preflight: WatchDevicePreflight(batteryPct: 60, freeStorageBytes: 8_000_000),
            transport: massAdapter, nowMs: 500
        )
        XCTAssertEqual(liveReceipt.target, .capsule)
        XCTAssertGreaterThanOrEqual(central.writtenChunks.count, 4)
    }
}
