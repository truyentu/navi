import Foundation
#if canImport(UIKit)
import UIKit
#endif
import XCTest
@testable import NaviApp
import NaviCoreStub
import HuaweiWearEngineIos

private final class SyncHuaweiSdkMock: WearEngineSdkClientProtocol {
    var onReceivePeerMessage: ((Data) -> Void)?
    var sentPayloads: [Data] = []
    func pingPeer(completion: @escaping (Int) -> Void) { completion(WearEngineSdkErrorCode.success.rawValue) }
    func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void) {
        sentPayloads.append(base64Utf8)
        completion(WearEngineSdkErrorCode.messageSendSuccess.rawValue)
    }
    func openHuaweiHealthForAppSwitch() -> Bool { true }
}

private final class TrackingHuaweiTxSource: HuaweiUwpTxSourceProtocol {
    var queue: [TxPacket] = []
    var ackedSeqs: [UInt8] = []
    var receivedWatchFrames: [Data] = []
    func pollNextTxFrame(nowMs: UInt64) -> TxPacket? { queue.isEmpty ? nil : queue.removeFirst() }
    func ackTxFrame(seq: UInt8, nowMs: UInt64) { ackedSeqs.append(seq) }
    func handleWatchBytes(rawFrame: Data) throws -> WatchAction? { receivedWatchFrames.append(rawFrame); return nil }
}

final class HuaweiBridgeAndJournalHardeningTests: XCTestCase {
    func testSessionBridgePrioritizesDeferredP1OverPolledP2AfterCooldownAndAcksAllPackets() throws {
        let sdk = SyncHuaweiSdkMock()
        let bridge = WearEngineBridge(sdkClient: sdk)
        let monitor = BgHealthMonitor(physicalMemoryBytes: 4_000_000_000)
        let source = TrackingHuaweiTxSource()
        let sessionBridge = HuaweiUwpSessionBridge(coreSession: source, wearBridge: bridge, healthMonitor: monitor)

        let p1a = TxPacket(priority: .p1LatestTelemetry, seq: 1, wireBytes: Data([0xA1, 0x02, 1, 0, 1]))
        let p1b = TxPacket(priority: .p1LatestTelemetry, seq: 2, wireBytes: Data([0xA1, 0x02, 2, 0, 2]))
        let p1c = TxPacket(priority: .p1LatestTelemetry, seq: 3, wireBytes: Data([0xA1, 0x02, 3, 0, 3]))
        let p2Drop = TxPacket(priority: .p2PreemptibleMap, seq: 4, wireBytes: Data([0xA1, 0x03, 4, 0, 4]))
        let p2PostCooldown = TxPacket(priority: .p2PreemptibleMap, seq: 5, wireBytes: Data([0xA1, 0x03, 5, 0, 5]))

        source.queue = [p1a, p1b, p1c, p2Drop, p2PostCooldown]
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 1_000)) // sends seq 1
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_200))    // defers seq 2
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_300))    // replaces seq 2 (must ACK 2) with seq 3
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_400))    // drops seq 4 (must ACK 4), keeps P1 seq 3

        // Cooldown expired at 2_100 while queue returns P2 seq 5 -> MUST send deferred P1 seq 3 first, defer P2 seq 5
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 2_100))
        XCTAssertEqual(sdk.sentPayloads.last, Data(p1c.wireBytes.base64EncodedString().utf8))

        // Next cooldown expires at 3_200 -> drains deferred P2 seq 5
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 3_200))
        XCTAssertEqual(sdk.sentPayloads.last, Data(p2PostCooldown.wireBytes.base64EncodedString().utf8))
        XCTAssertEqual(Set(source.ackedSeqs), Set([1, 2, 3, 4, 5]))
    }

    func testSessionBridgeAcksDroppedOversizedFrameAndEnforcesCooldownOnOutOfOrderTimestamp() throws {
        let sdk = SyncHuaweiSdkMock()
        let bridge = WearEngineBridge(sdkClient: sdk, maxBase64Chars: 1_024)
        let monitor = BgHealthMonitor(physicalMemoryBytes: 4_000_000_000)
        let source = TrackingHuaweiTxSource()
        let sessionBridge = HuaweiUwpSessionBridge(coreSession: source, wearBridge: bridge, healthMonitor: monitor)

        // 1) Oversized frame throws payloadTooLarge, STILL ACKs seq, and rolls back cooldown timestamp
        let oversized = TxPacket(priority: .p2PreemptibleMap, seq: 10, wireBytes: Data(repeating: 0x7F, count: 800))
        let validP1 = TxPacket(priority: .p1LatestTelemetry, seq: 11, wireBytes: Data([0xA1, 0x02, 11, 0, 1]))
        let staleTsP1 = TxPacket(priority: .p1LatestTelemetry, seq: 12, wireBytes: Data([0xA1, 0x02, 12, 0, 2]))
        source.queue = [oversized, validP1, staleTsP1]

        XCTAssertThrowsError(try sessionBridge.pumpNextFrame(nowMs: 1_000)) { err in
            guard case .payloadTooLarge? = err as? WearEngineBridgeError else {
                return XCTFail("Expected payloadTooLarge, got \(err)")
            }
        }
        XCTAssertTrue(source.ackedSeqs.contains(10), "Dropped oversized frame must still be ACKed in coreSession")

        // Cooldown was rolled back on throw -> immediate next pump at 1_100 sends seq 11
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 1_100))
        XCTAssertEqual(sdk.sentPayloads.count, 1)

        // 2) Out-of-order earlier timestamp (1_050 < 1_100) MUST remain within cooldown (NOT bypass rate limit)
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_050), "Out-of-order timestamp < lastPumpMs must stay in cooldown")
        XCTAssertEqual(sdk.sentPayloads.count, 1)

        // Once monotonic clock passes cooldown (2_100), deferred seq 12 drains cleanly
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 2_100))
        XCTAssertEqual(sdk.sentPayloads.count, 2)
        XCTAssertEqual(Set(source.ackedSeqs), Set([10, 11, 12]))
    }

    func testSessionBridgeRecordsPeerHeartbeatOnSendSuccessAndWatchReceive() throws {
        var fakeNowMs: UInt64 = 1_000
        let sdk = SyncHuaweiSdkMock()
        let bridge = WearEngineBridge(sdkClient: sdk, nowMsProvider: { fakeNowMs })
        let monitor = BgHealthMonitor(physicalMemoryBytes: 6_000_000_000, nowMsProvider: { fakeNowMs })
        let source = TrackingHuaweiTxSource()
        let sessionBridge = HuaweiUwpSessionBridge(
            coreSession: source, wearBridge: bridge, healthMonitor: monitor, nowMsProvider: { fakeNowMs }
        )

        source.queue = [TxPacket(priority: .p1LatestTelemetry, seq: 1, wireBytes: Data([0xA1, 0x02, 1, 0, 1]))]
        _ = try sessionBridge.pumpNextFrame(nowMs: 1_000)

        // 16s later in background with no further heartbeat -> BgHealthMonitor detects peer stall
        let stalled = monitor.evaluate(
            availableHeadroomBytes: 350 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 17_000
        )
        XCTAssertEqual(stalled.suggestedCatalogCode, .huaweiWeError)
        XCTAssertGreaterThanOrEqual(stalled.severity, .warning)

        // Incoming watch frame refreshes peer heartbeat -> clears stall escalation
        fakeNowMs = 18_000
        let watchBytes = Data([0xA1, 0x05, 0x01, 0x00, 0x00])
        sdk.onReceivePeerMessage?(watchBytes)
        XCTAssertEqual(source.receivedWatchFrames.count, 1)

        let healthy = monitor.evaluate(
            availableHeadroomBytes: 350 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 20_000
        )
        XCTAssertNil(healthy.suggestedCatalogCode)
    }

    func testBgHealthMonitorConcurrentObserverStartStopPreventsDuplicateObserverLeak() throws {
        XCTAssertGreaterThan(WearEngineBridge.monotonicNowMs(), 0)
        #if canImport(UIKit)
        let customNC = NotificationCenter()
        let monitor = BgHealthMonitor(
            physicalMemoryBytes: 4_000_000_000,
            notificationCenter: customNC,
            autoSubscribeSystemNotifications: false,
            nowMsProvider: { 10_000 }
        )
        DispatchQueue.concurrentPerform(iterations: 32) { i in
            if i % 2 == 0 {
                monitor.startObservingSystemNotifications()
            } else {
                monitor.stopObservingSystemNotifications()
            }
        }
        monitor.startObservingSystemNotifications()

        let exp = expectation(description: "single observer handles single memory warning")
        exp.assertForOverFulfill = true
        monitor.onAssessmentChanged = { _ in exp.fulfill() }
        customNC.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        wait(for: [exp], timeout: 2.0)
        let drain = expectation(description: "drain main queue")
        DispatchQueue.main.async { drain.fulfill() }
        wait(for: [drain], timeout: 2.0)
        XCTAssertEqual(monitor.recentMemoryWarningCount, 1, "Concurrent start/stop must not leak duplicate observers")
        monitor.stopObservingSystemNotifications()
        #endif
    }

    func testRideJournalStoreThrowsStatementFailedAfterClose() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ride_closed_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = try SQLiteRideJournalStore(databaseURL: dir.appendingPathComponent("rides.sqlite"))
        let now = Date()
        let ride = RideRecord(
            id: "r-closed", title: "Test", startedAt: now, endedAt: now,
            distanceKm: 1.0, movingSeconds: 60, stoppedSeconds: 0,
            avgSpeedKph: 30, maxSpeedKph: 40, speedCamsPassed: 0,
            estimatedFuelLiters: 0.05, estimatedEnergyKwh: 0.1, waypoints: []
        )
        let pin = ParkedVehiclePin(lat: 10.77, lon: 106.70, savedAt: now, noteVi: "Bãi xe")
        try store.saveRide(ride)
        try store.saveParkedPin(pin)
        store.close()

        XCTAssertThrowsError(try store.saveRide(ride)) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.fetchRides()) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.pruneRides(olderThanDays: 30)) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.deleteAllRides()) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.saveParkedPin(pin)) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.fetchParkedPin()) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
        XCTAssertThrowsError(try store.clearParkedPin()) { XCTAssertEqual($0 as? RideJournalError, .statementFailed) }
    }

    func testWearEngineBridgeDefaultForceUnlock1500MsAndMaxBase64ClampedAt1024() throws {
        XCTAssertEqual(WearEngineBridge.defaultForceUnlockMs, 1_500)
        XCTAssertEqual(WearEngineBridge.defaultMaxBase64Chars, 1_024)

        let heldSdk = SyncHuaweiSdkMock()
        let bridge = WearEngineBridge(sdkClient: heldSdk, maxBase64Chars: 4_096)
        let oversized = Data(repeating: 0x5A, count: 800) // 1068 Base64 chars > 1024 ceiling
        XCTAssertThrowsError(try bridge.sendUwpFrame(oversized, nowMs: 1_000)) { err in
            XCTAssertEqual(err as? WearEngineBridgeError, .payloadTooLarge(base64Chars: 1_068, limit: 1_024))
        }

        final class HoldSdk: WearEngineSdkClientProtocol {
            var onReceivePeerMessage: ((Data) -> Void)?
            func pingPeer(completion: @escaping (Int) -> Void) { completion(0) }
            func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void) {}
            func openHuaweiHealthForAppSwitch() -> Bool { true }
        }
        let defaultBridge = WearEngineBridge(sdkClient: HoldSdk())
        _ = try defaultBridge.sendUwpFrame(Data([0xA1, 0x02, 1, 0, 1]), nowMs: 10_000)
        XCTAssertNil(defaultBridge.evaluateWatchdog(nowMs: 11_499))
        XCTAssertEqual(defaultBridge.evaluateWatchdog(nowMs: 11_500), .updatingStuck(stalledMs: 1_500))
    }
}
