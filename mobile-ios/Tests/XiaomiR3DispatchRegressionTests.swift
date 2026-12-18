import CoreBluetooth
import Foundation
import SQLite3
import XCTest
@testable import NaviApp
@testable import XiaomiIosBleV2

final class XiaomiR3DispatchRegressionTests: XCTestCase {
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

    func testM1WillRestoreStateUnknownThenPoweredOnDefersDiscoveryAndTerminalStatesClear() throws {
        let client = LiveCoreBluetoothCentralClient(restorationIdentifierForTesting: "vn.navi.test.m1.\(UUID().uuidString)")
        let ble = BleV2Transport(core: StrictNonceBleV2Core(), central: client)
        let pid = UUID()
        var disconnectEvents: [UUID] = []
        let origDisconnect = client.onDidDisconnect
        client.onDidDisconnect = { id, err in disconnectEvents.append(id); origDisconnect?(id, err) }

        // 1) willRestoreState arrives while central.state == .unknown -> MUST defer discovery, NOT call discover/setNotify yet
        let planUnknown = client.handleWillRestoreState(connectedIds: [pid], primary: nil, centralState: .unknown)
        if !planUnknown.connectedIds.isEmpty { planUnknown.restoreCb?(planUnknown.connectedIds) }
        XCTAssertNil(planUnknown.discoverPeripheralId, "Must NOT discover services before central reaches .poweredOn")
        XCTAssertTrue(planUnknown.notifyTargets.isEmpty)
        XCTAssertTrue(client.hasPendingRestoreDiscovery)
        XCTAssertEqual(client.pendingRestoreDiscoveryTargetId, pid)
        XCTAssertEqual(client.connectedPeripheralId, pid)
        XCTAssertEqual(ble.state, .connected)
        XCTAssertEqual(ble.activePeripheralId, pid)

        // 2) centralManagerDidUpdateState(.unknown) MUST NOT clear activePeripheral or pendingRestoreDiscovery
        let onUnknown = client.simulateCentralStateUpdateForTesting(.unknown)
        XCTAssertNil(onUnknown.discoverPeripheralId)
        XCTAssertNil(onUnknown.droppedId)
        XCTAssertTrue(disconnectEvents.isEmpty, ".unknown must NOT emit disconnect")
        XCTAssertEqual(client.connectedPeripheralId, pid, ".unknown must NOT clear restored peripheral")
        XCTAssertTrue(client.hasPendingRestoreDiscovery)
        XCTAssertEqual(ble.state, .connected)
        XCTAssertEqual(ble.activePeripheralId, pid)

        // 3) centralManagerDidUpdateState(.poweredOn) flushes deferred restore discovery cleanly
        let onPowerOn = client.simulateCentralStateUpdateForTesting(.poweredOn)
        XCTAssertEqual(onPowerOn.discoverPeripheralId, pid, ".poweredOn must trigger deferred discovery for restored peripheral")
        XCTAssertFalse(client.hasPendingRestoreDiscovery)
        XCTAssertEqual(client.connectedPeripheralId, pid)
        XCTAssertEqual(ble.state, .connected)

        // 4) Terminal states (.poweredOff, .unauthorized, .unsupported, .resetting) MUST clear active & pending restore
        for terminalState in [CBManagerState.poweredOff, .unauthorized, .unsupported, .resetting] {
            let p = UUID()
            let rPlan = client.handleWillRestoreState(connectedIds: [p], primary: nil, centralState: .unknown)
            if !rPlan.connectedIds.isEmpty { rPlan.restoreCb?(rPlan.connectedIds) }
            XCTAssertTrue(client.hasPendingRestoreDiscovery)

            let term = client.simulateCentralStateUpdateForTesting(terminalState)
            XCTAssertEqual(term.droppedId, p, "State \(terminalState.rawValue) must clear and report dropped peripheral")
            XCTAssertNil(client.connectedPeripheralId)
            XCTAssertFalse(client.hasPendingRestoreDiscovery)
            XCTAssertEqual(ble.state, .disconnected)

            let afterReset = client.simulateCentralStateUpdateForTesting(.poweredOn)
            XCTAssertNil(afterReset.discoverPeripheralId, "Cleared peripheral must not rediscover on later .poweredOn")
        }

        // 5) willRestoreState arriving when already .poweredOn triggers discovery immediately without deferring
        let pDirect = UUID()
        let directPlan = client.handleWillRestoreState(connectedIds: [pDirect], primary: nil, centralState: .poweredOn)
        XCTAssertEqual(directPlan.discoverPeripheralId, pDirect)
        XCTAssertFalse(client.hasPendingRestoreDiscovery)
    }

    func testM2DropOrAbortAfterBleV2EncryptForcesLinkLostAndRequiresReHandshake() throws {
        // Case A: Ciphertext expands beyond maxPendingChunks AFTER bleV2EncryptFrame -> .linkLost
        let centralA = PacedAsyncBleCentralClient()
        centralA.autoAckWrites = false
        let coreA = StrictNonceBleV2Core()
        coreA.ciphertextOverheadBytes = 1_100
        let bleA = BleV2Transport(core: coreA, central: centralA, maxPendingChunks: 4)
        try authenticate(bleA)
        bleA.acknowledgeChunksWritten(2, nowMs: 1_050)

        let callsBeforeA = coreA.encryptCalls
        XCTAssertThrowsError(try bleA.sendEncryptedUwpFrame(Data(repeating: 0x11, count: 32), nowMs: 2_000)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .queueFull)
        }
        XCTAssertEqual(coreA.encryptCalls, callsBeforeA + 1, "Encrypt ran and advanced AES-CCM TX nonce")
        XCTAssertEqual(bleA.state, .linkLost, "Abort after encrypt must transition to .linkLost")
        XCTAssertThrowsError(try bleA.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x01]), nowMs: 2_010)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .linkLost)
        }
        XCTAssertEqual(coreA.encryptCalls, callsBeforeA + 1, "Subsequent send in .linkLost must not burn another nonce")

        // Case B: Non-blocking overflow when actual split.count > preCheckNeeded AFTER encrypt -> .linkLost, re-handshake recovers
        let centralB = PacedAsyncBleCentralClient()
        centralB.autoAckWrites = false
        let coreB = StrictNonceBleV2Core()
        let bleB = BleV2Transport(core: coreB, central: centralB, maxPendingChunks: 4)
        try authenticate(bleB)
        bleB.acknowledgeChunksWritten(2, nowMs: 1_050)
        _ = try bleB.sendEncryptedUwpFrame(Data(repeating: 0x22, count: 500), nowMs: 1_100) // 3 chunks pending, 1 slot free
        XCTAssertEqual(bleB.pendingChunkCount, 3)

        coreB.ciphertextOverheadBytes = 220 // 32 + 28 <= 244 passes preCheck (1 chunk), but 32 + 220 = 252 needs 2 chunks!
        let callsBeforeB = coreB.encryptCalls
        XCTAssertThrowsError(try bleB.sendEncryptedUwpFrame(Data(repeating: 0x33, count: 32), nowMs: 1_200)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .queueFull)
        }
        XCTAssertEqual(coreB.encryptCalls, callsBeforeB + 1)
        XCTAssertEqual(bleB.state, .linkLost)

        // Re-handshake recovers session cleanly
        coreB.ciphertextOverheadBytes = 0
        centralB.syncAckWrites = true
        try authenticate(bleB, nowMs: 1_300)
        XCTAssertEqual(bleB.state, .authenticated)
        XCTAssertEqual(try bleB.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x02, 0x00, 0x01]), nowMs: 1_400), 1)

        // Case C: Async ATT write error arriving after send returns also transitions .authenticated -> .linkLost
        var asyncErr: Error?
        bleB.onWriteError = { asyncErr = $0 }
        centralB.onDidCompleteWrite005E?(1, NSError(domain: "CBATTErrorDomain", code: 14))
        XCTAssertNotNil(asyncErr)
        XCTAssertEqual(bleB.state, .linkLost)
        XCTAssertThrowsError(try bleB.sendEncryptedUwpFrame(Data([0xA1, 0x02, 0x03]), nowMs: 1_500)) {
            XCTAssertEqual($0 as? BleV2AdapterError, .linkLost)
        }
    }

    func testM3MiFitnessStructuredMaskedJsonPrioritizedOverNoiseAndSkipsVirtualTables() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("mi_m3_\(UUID().uuidString)")
        let src = root.appendingPathComponent("src")
        let sandbox = root.appendingPathComponent("sandbox")
        try fm.createDirectory(at: src, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        var db: OpaquePointer?
        defer { if let db { sqlite3_close(db) } }
        XCTAssertEqual(sqlite3_open(src.appendingPathComponent("manifest.sqlite").path, &db), SQLITE_OK)
        let sql = """
        PRAGMA journal_mode=WAL;
        CREATE VIRTUAL TABLE fts_notes USING fts4(body);
        INSERT INTO fts_notes VALUES ('11223344556677889900aabbccddeeff');
        CREATE TABLE device_meta (id INT, detail TEXT);
        INSERT INTO device_meta VALUES (1, '{"device_id":"a1b2c3d4e5f60718293a4b5c6d7e8f90","authKey":"****masked****"}');
        """
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        XCTAssertThrowsError(try MiFitnessSqlitePicker().importAndExtractAuthKeys(from: src, sandboxRoot: sandbox)) { err in
            XCTAssertEqual(err as? MiFitnessSqliteError, .authKeyMasked)
        }
    }
}
