import CoreBluetooth
import Foundation
import XCTest
@testable import NaviApp
import NaviCoreStub
import XiaomiIosBleV2

final class MockBleCentralClient: BleCentralClientProtocol {
    var isBluetoothPoweredOn = true
    var restorationIdentifier = BleV2Constants.restorationIdentifier
    var connectedPeripheralId: UUID?
    var maxWriteValueLength = 244
    var onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)?
    var onDidBecomeReady: ((UUID) -> Void)?
    var onDidReceiveNotify005F: ((Data) -> Void)?
    var onDidCompleteWrite005E: ((Int, Error?) -> Void)?
    var onReadyToWrite005E: (() -> Void)?
    var onDidRestorePeripherals: (([UUID]) -> Void)?
    var onDidDisconnect: ((UUID, Error?) -> Void)?
    var connectError: Error?
    var writtenChunks: [Data] = []
    var cancelConnectionCalls: [UUID] = []
    var scanCount = 0

    func startScanningForFE95() { scanCount += 1 }
    func connect(peripheralId: UUID) throws {
        if let connectError { throw connectError }
        connectedPeripheralId = peripheralId
    }
    func writeChunkTo005E(_ chunk: Data) throws { writtenChunks.append(chunk) }
    func cancelPeripheralConnection(peripheralId: UUID) {
        cancelConnectionCalls.append(peripheralId)
        if connectedPeripheralId == peripheralId { connectedPeripheralId = nil }
    }
}

final class XiaomiBleV2AdapterTests: XCTestCase {
    private func makeCoreSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-m1-i3-ble",
            deviceProfileJson: #"{"model_id":"xiaomi.band9pro"}"#
        ))
    }

    private func authenticateTransport(
        _ transport: BleV2Transport,
        peripheralId: UUID = UUID(),
        nowMs: UInt64 = 1_000
    ) throws {
        try transport.connect(peripheralId: peripheralId, nowMs: nowMs)
        let nonce = Data(repeating: 0xAA, count: 16)
        _ = try transport.startHandshake(phoneNonce16: nonce, nowMs: nowMs + 100)
        _ = try transport.handleStep2Challenge(
            phoneNonce16: nonce,
            watchNonce16: Data(repeating: 0xBB, count: 16),
            watchHmac32: Data(repeating: 0xCC, count: 32),
            candidateKeys: [Data(repeating: 0x12, count: 16)],
            nowMs: nowMs + 200
        )
        _ = try transport.sendStep3Capabilities(phoneName: "iPhone", nowMs: nowMs + 300)
        transport.acknowledgeChunksWritten(2, nowMs: nowMs + 300)
    }

    func testCoreBluetoothConstantsStateRestorationHandshakeAndChunking() throws {
        XCTAssertEqual(BleV2Constants.serviceUUID, CBUUID(string: "FE95"))
        XCTAssertEqual(BleV2Constants.txWriteCharacteristicUUID, CBUUID(string: "005E"))
        XCTAssertEqual(BleV2Constants.rxNotifyCharacteristicUUID, CBUUID(string: "005F"))
        XCTAssertEqual(BleV2Constants.defaultChunkBytes, 244)
        XCTAssertNotEqual(BleV2Constants.defaultLeastPrivilegeCapability, 0)
        XCTAssertNotEqual(~BleV2Constants.defaultLeastPrivilegeCapability, 0)

        let session = try makeCoreSession()
        let central = MockBleCentralClient()
        let transport = BleV2Transport(core: NaviCoreBleV2Delegate(session: session), central: central)
        let pid = UUID()

        transport.restoreConnectedPeripherals([pid], nowMs: 1_000)
        XCTAssertEqual(transport.activePeripheralId, pid)
        XCTAssertEqual(transport.state, .connected)

        let nonce = Data(repeating: 0xAA, count: 16)
        let step1 = try transport.startHandshake(phoneNonce16: nonce, nowMs: 1_100)
        XCTAssertEqual(step1.count, 18)
        let step2 = try transport.handleStep2Challenge(
            phoneNonce16: nonce, watchNonce16: Data(repeating: 0xBB, count: 16),
            watchHmac32: Data(repeating: 0xCC, count: 32),
            candidateKeys: [Data(repeating: 0x12, count: 16)], nowMs: 1_200
        )
        XCTAssertTrue(step2.matched)
        _ = try transport.sendStep3Capabilities(phoneName: "iPhone", nowMs: 1_300)
        XCTAssertEqual(transport.state, .authenticated)

        let bigFrame = Data(repeating: 0x42, count: 600)
        let chunks = try transport.sendEncryptedUwpFrame(bigFrame, nowMs: 1_400)
        XCTAssertEqual(chunks, 3)
        XCTAssertTrue(central.writtenChunks.suffix(3).allSatisfy { $0.count <= 244 })

        var received: Data?
        transport.onDecryptedUwpFrame = { received = $0 }
        let sampleUwp = try encodeUwpFrame(
            frame: UwpFrame(msgType: 0x05, seq: 1, flags: 0, payload: Data([1, 0, 9, 0, 0, 0, 0, 80, 55]))
        )
        let decrypted = try transport.handleIncomingNotify005F(sampleUwp, nowMs: 1_500)
        XCTAssertEqual(decrypted, sampleUwp)
        XCTAssertEqual(received, sampleUwp)
        let watchAct = try session.handleWatchBytes(rawFrame: decrypted)
        XCTAssertEqual(watchAct?.eventType, 9)
    }

    func testRejectsAllOnesCapabilityZeroMaskEmptyNameAndBadStep2() throws {
        let session = try makeCoreSession()
        let central = MockBleCentralClient()
        let transport = BleV2Transport(core: NaviCoreBleV2Delegate(session: session), central: central)
        try transport.connect(peripheralId: UUID(), nowMs: 100)
        let nonce = Data(repeating: 0x11, count: 16)
        let watchNonce = Data(repeating: 0x22, count: 16)
        let hmac = Data(repeating: 0x33, count: 32)
        _ = try transport.startHandshake(phoneNonce16: nonce, nowMs: 150)

        XCTAssertThrowsError(try transport.handleStep2Challenge(
            phoneNonce16: nonce, watchNonce16: watchNonce, watchHmac32: hmac, candidateKeys: [], nowMs: 200
        )) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .authKeyRejected)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleAuthKeyRejected.rawValue)
        }

        _ = try transport.handleStep2Challenge(
            phoneNonce16: nonce, watchNonce16: watchNonce, watchHmac32: hmac,
            candidateKeys: [Data(repeating: 0x99, count: 16)], nowMs: 250
        )
        let beforeWrites = central.writtenChunks.count
        XCTAssertThrowsError(try transport.sendStep3Capabilities(
            leastPrivilegeCapability: 0xFFFF_FFFF, phoneName: "iPhone", nowMs: 300
        )) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .invalidCapabilityMask)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.invalidBleInput.rawValue)
        }
        XCTAssertThrowsError(try transport.sendStep3Capabilities(
            leastPrivilegeCapability: 0, phoneName: "iPhone", nowMs: 310
        )) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .invalidCapabilityMask)
        }
        XCTAssertThrowsError(try transport.sendStep3Capabilities(
            leastPrivilegeCapability: 0x0003, phoneName: "   ", nowMs: 320
        )) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .emptyPhoneName)
        }
        XCTAssertEqual(central.writtenChunks.count, beforeWrites)
        XCTAssertEqual(transport.state, .step2Verified)
    }

    func testLinkLossWatchdogQueueFullAndCompanionConflictMapping() throws {
        let session = try makeCoreSession()
        let central = MockBleCentralClient()
        central.connectError = BleV2AdapterError.sessionHeldByCompanion
        let transport = BleV2Transport(
            core: NaviCoreBleV2Delegate(session: session),
            central: central,
            maxPendingChunks: 2
        )

        XCTAssertThrowsError(try transport.connect(peripheralId: UUID(), nowMs: 1_000)) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .sessionHeldByCompanion)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleSessionHeldByCompanion.rawValue)
        }

        central.connectError = nil
        try authenticateTransport(transport, nowMs: 2_000)
        _ = try transport.sendEncryptedUwpFrame(Data(repeating: 0x01, count: 400), nowMs: 2_500) // 2 chunks
        XCTAssertThrowsError(try transport.sendEncryptedUwpFrame(Data(repeating: 0x02, count: 100), nowMs: 2_600)) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .queueFull)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleQueueFull.rawValue)
        }

        // Link watchdog > 10_000 ms without watch activity -> BLE_LINK_LOST
        XCTAssertNoThrow(try transport.checkLinkWatchdog(nowMs: 12_300))
        XCTAssertThrowsError(try transport.checkLinkWatchdog(nowMs: 12_301)) { err in
            XCTAssertEqual(err as? BleV2AdapterError, .linkLost)
            XCTAssertEqual(XiaomiAdapterErrorMapper.map(err).code, NaviErrorCode.bleLinkLost.rawValue)
        }
        XCTAssertEqual(transport.state, .linkLost)
    }

    func testAutoYieldAfter30sAndFourHourSoak14400Ticks() throws {
        let session = try makeCoreSession()
        let central = MockBleCentralClient()
        let transport = BleV2Transport(core: NaviCoreBleV2Delegate(session: session), central: central)
        let pid = UUID()
        try authenticateTransport(transport, peripheralId: pid, nowMs: 1_000)

        _ = try session.startTrip(routeIndex: 0)
        var nowMs: UInt64 = 2_000
        for tick in 0..<14_400 {
            nowMs += 1_000
            session.pushSensorSample(sample: SensorSample(
                timestampMs: nowMs, lat: 10.7769, lon: 106.7009, accuracyM: 5,
                dopplerSpeedMps: 9.5, bearingDeg: 90, accelVar: 0.2, gyroNorm: 0.1, pressureHpa: 1012
            ))
            if let pkt = session.pollNextTxFrame(nowMs: nowMs) {
                let sent = try transport.sendEncryptedUwpFrame(pkt.wireBytes, nowMs: nowMs)
                transport.acknowledgeChunksWritten(sent, nowMs: nowMs)
                session.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
            }
            if tick % 3_600 == 0 {
                XCTAssertFalse(transport.evaluateAutoYield(nowMs: nowMs))
            }
        }
        XCTAssertEqual(central.cancelConnectionCalls.count, 0)
        XCTAssertEqual(transport.pendingChunkCount, 0)

        session.stopTrip()
        XCTAssertFalse(transport.evaluateAutoYield(nowMs: nowMs + 15_000))
        XCTAssertFalse(transport.evaluateAutoYield(nowMs: nowMs + 29_999))
        XCTAssertEqual(central.cancelConnectionCalls.count, 0)

        XCTAssertTrue(transport.evaluateAutoYield(nowMs: nowMs + 30_000))
        XCTAssertEqual(central.cancelConnectionCalls, [pid])
        XCTAssertEqual(transport.state, .yieldedToCompanion)
        XCTAssertEqual(transport.yieldCount, 1)
        XCTAssertFalse(transport.evaluateAutoYield(nowMs: nowMs + 40_000))
    }
}
