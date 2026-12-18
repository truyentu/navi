import Foundation
#if canImport(UIKit)
import UIKit
#endif
import XCTest
@testable import NaviApp
import NaviCoreStub
import HuaweiWearEngineIos

private final class ConcurrentMockWearEngineSdk: WearEngineSdkClientProtocol {
    private let lock = NSLock()
    private let callbackQueue = DispatchQueue(label: "test.huawei.sdk.cb", attributes: .concurrent)
    private let callbackGroup = DispatchGroup()
    var onReceivePeerMessage: ((Data) -> Void)?
    var nextPingCode = WearEngineSdkErrorCode.success.rawValue
    var nextSendCode = WearEngineSdkErrorCode.messageSendSuccess.rawValue
    var asyncMode = false
    var holdSendCompletions = false

    private var _activeCalls = 0
    private var _maxConcurrentCalls = 0
    private var _sentPayloads: [Data] = []
    private var _pendingCompletions: [(Int) -> Void] = []

    var maxConcurrentCalls: Int { lock.lock(); defer { lock.unlock() }; return _maxConcurrentCalls }
    var sentPayloads: [Data] { lock.lock(); defer { lock.unlock() }; return _sentPayloads }

    func pingPeer(completion: @escaping (Int) -> Void) {
        let code = lock.withLock { nextPingCode }
        completion(code)
    }

    func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void) {
        let (isAsync, isHeld, code) = lock.withLock { () -> (Bool, Bool, Int) in
            _activeCalls += 1
            _maxConcurrentCalls = max(_maxConcurrentCalls, _activeCalls)
            _sentPayloads.append(base64Utf8)
            return (asyncMode, holdSendCompletions, nextSendCode)
        }
        if isHeld {
            lock.withLock {
                _pendingCompletions.append { [weak self] finishCode in
                    self?.lock.withLock { self?._activeCalls = max(0, (self?._activeCalls ?? 1) - 1) }
                    completion(finishCode)
                }
            }
        } else if isAsync {
            callbackGroup.enter()
            callbackQueue.asyncAfter(deadline: .now() + .microseconds(150)) { [weak self] in
                self?.lock.withLock { self?._activeCalls = max(0, (self?._activeCalls ?? 1) - 1) }
                completion(code)
                self?.callbackGroup.leave()
            }
        } else {
            lock.withLock { _activeCalls = max(0, _activeCalls - 1) }
            completion(code)
        }
    }

    func waitForAllCallbacks(timeout: TimeInterval = 5.0) -> Bool {
        callbackGroup.wait(timeout: .now() + timeout) == .success
    }

    func completeNextSend(code: Int) {
        let cb: ((Int) -> Void)? = lock.withLock {
            guard !_pendingCompletions.isEmpty else { return nil }
            return _pendingCompletions.removeFirst()
        }
        cb?(code)
    }

    func openHuaweiHealthForAppSwitch() -> Bool { true }
}

private final class MockHuaweiUwpTxSource: HuaweiUwpTxSourceProtocol {
    var queue: [TxPacket] = []
    var ackedSeqs: [UInt8] = []

    func pollNextTxFrame(nowMs: UInt64) -> TxPacket? {
        queue.isEmpty ? nil : queue.removeFirst()
    }
    func ackTxFrame(seq: UInt8, nowMs: UInt64) { ackedSeqs.append(seq) }
    func handleWatchBytes(rawFrame: Data) throws -> WatchAction? { nil }
}

final class HuaweiAdapterHardeningTests: XCTestCase {
    func testDrainedPendingSlotUsesMonotonicDrainTimeNotOldEnqueuedTimestamp() throws {
        var fakeNowMs: UInt64 = 1_000
        let sdk = ConcurrentMockWearEngineSdk()
        sdk.holdSendCompletions = true
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000, nowMsProvider: { fakeNowMs })

        let f1 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([1, 2, 3])))
        let f2 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 2, flags: 1, payload: Data([4, 5, 6])))

        _ = try bridge.sendUwpFrame(f1, nowMs: 1_000)
        // Frame 2 is queued early (1_050 ms), while Frame 1 takes 1_900 ms to finish at 2_900 ms
        fakeNowMs = 1_050
        _ = try bridge.sendUwpFrame(f2, nowMs: fakeNowMs)

        fakeNowMs = 2_900
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertTrue(bridge.isTransferring)
        // At 3_050 ms: 2_000 ms after enqueuedAtMs (1_050) but only 150 ms after drain (2_900) -> NO false positive
        XCTAssertNil(bridge.evaluateWatchdog(nowMs: 3_050), "Drained Frame 2 must not falsely trip watchdog using old enqueuedAtMs")
        XCTAssertNil(bridge.evaluateWatchdog(nowMs: 4_899))

        let stuck = bridge.evaluateWatchdog(nowMs: 4_900)
        XCTAssertEqual(stuck, .updatingStuck(stalledMs: 2_000))
    }

    func testPingFailureWhileTransferringUnlocksInFlightAndFencesStaleCallback() throws {
        let sdk = ConcurrentMockWearEngineSdk()
        sdk.holdSendCompletions = true
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000)

        let frame = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([1, 2])))
        _ = try bridge.sendUwpFrame(frame, nowMs: 1_000)
        XCTAssertTrue(bridge.isTransferring)

        sdk.nextPingCode = WearEngineSdkErrorCode.appSwitchRequired.rawValue
        bridge.ping(nowMs: 1_200)
        XCTAssertEqual(bridge.state, .awaitingAppSwitchRecovery)
        XCTAssertFalse(bridge.isTransferring, "Failed ping must unlock active in-flight transfer cleanly")
        XCTAssertEqual(bridge.currentInFlightCount, 0)

        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertEqual(bridge.state, .awaitingAppSwitchRecovery)
    }

    func testConcurrentMultiThreadedSendAndWatchdogStressMaintainsStrictOneInFlight() throws {
        let frame = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([9, 8, 7])))

        // Phase A: Pure multi-threaded send contention -> strict 1-in-flight at both bridge & SDK boundary
        let sdkA = ConcurrentMockWearEngineSdk()
        sdkA.asyncMode = true
        let bridgeA = WearEngineBridge(sdkClient: sdkA, forceUnlockMs: 2_000)
        DispatchQueue.concurrentPerform(iterations: 120) { i in
            _ = try? bridgeA.sendUwpFrame(frame, isCriticalP0: (i % 11 == 0), nowMs: UInt64(10_000 + i * 5))
            _ = bridgeA.state
        }
        XCTAssertTrue(sdkA.waitForAllCallbacks(timeout: 5.0))
        XCTAssertEqual(bridgeA.maxObservedInFlight, 1)
        XCTAssertEqual(sdkA.maxConcurrentCalls, 1)
        XCTAssertFalse(bridgeA.isTransferring)
        XCTAssertEqual(bridgeA.currentInFlightCount, 0)

        // Phase B: Real watchdog force-unlocks (ts span 6_000 ms >> forceUnlockMs 200 ms) + ping + sends
        let sdkB = ConcurrentMockWearEngineSdk()
        sdkB.asyncMode = true
        let bridgeB = WearEngineBridge(sdkClient: sdkB, forceUnlockMs: 200)
        DispatchQueue.concurrentPerform(iterations: 120) { i in
            let ts = UInt64(10_000 + i * 50)
            if i % 4 == 0 {
                _ = bridgeB.evaluateWatchdog(nowMs: ts)
            } else if i % 15 == 0 {
                bridgeB.ping(nowMs: ts)
            } else {
                _ = try? bridgeB.sendUwpFrame(frame, isCriticalP0: (i % 9 == 0), nowMs: ts)
            }
        }
        XCTAssertTrue(sdkB.waitForAllCallbacks(timeout: 5.0))
        XCTAssertGreaterThan(bridgeB.stuckRecoveryCount, 0, "Watchdog stress must genuinely trip force-unlock recovery")
        XCTAssertLessThanOrEqual(bridgeB.maxObservedInFlight, 1)
        XCTAssertFalse(bridgeB.isTransferring)
        XCTAssertEqual(bridgeB.currentInFlightCount, 0)
    }

    func testBgHealthMonitorDetectsPeerStallOn6GBAnd8GBNotificationAndLiveHeadroom() throws {
        let monitor6 = BgHealthMonitor(physicalMemoryBytes: 6_000_000_000)
        monitor6.recordPeerHeartbeat(nowMs: 1_000)
        let stalled6 = monitor6.evaluate(
            availableHeadroomBytes: 350 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 25_000
        )
        XCTAssertGreaterThanOrEqual(stalled6.severity, .warning)
        XCTAssertEqual(stalled6.suggestedCatalogCode, .huaweiWeError)
        XCTAssertNotNil(stalled6.advisoryTitleVi)

        let monitor8 = BgHealthMonitor(physicalMemoryBytes: 8_589_934_592)
        monitor8.recordPeerHeartbeat(nowMs: 1_000)
        let stalled8 = monitor8.evaluate(
            availableHeadroomBytes: 900 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 25_000
        )
        XCTAssertEqual(stalled8.severity, .warning)
        XCTAssertEqual(stalled8.suggestedCatalogCode, .huaweiWeError)
        XCTAssertLessThanOrEqual(stalled8.recommendedP2pHz, 1.0)
        XCTAssertNotNil(stalled8.advisoryTitleVi)

        #if canImport(UIKit)
        let customNC = NotificationCenter()
        let notified = expectation(description: "memory warning triggers assessment update")
        let notifMonitor = BgHealthMonitor(
            physicalMemoryBytes: 4_000_000_000,
            notificationCenter: customNC,
            autoSubscribeSystemNotifications: true,
            nowMsProvider: { 50_000 }
        )
        notifMonitor.onAssessmentChanged = { assessment in
            if assessment.severity == .critical { notified.fulfill() }
        }
        customNC.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        wait(for: [notified], timeout: 2.0)
        XCTAssertEqual(notifMonitor.recentMemoryWarningCount, 1)
        XCTAssertEqual(notifMonitor.latestAssessment.severity, .critical)
        #endif

        _ = BgHealthMonitor.liveAvailableHeadroomBytes()
    }

    func testHuaweiUwpSessionBridgePausesP2MapUnderMemoryPressureAndProtectsDeferredP1() throws {
        let sdk = ConcurrentMockWearEngineSdk()
        let bridge = WearEngineBridge(sdkClient: sdk)
        let monitor = BgHealthMonitor(physicalMemoryBytes: 4_000_000_000)
        let source = MockHuaweiUwpTxSource()
        let sessionBridge = HuaweiUwpSessionBridge(coreSession: source, wearBridge: bridge, healthMonitor: monitor)

        let p1 = TxPacket(priority: .p1LatestTelemetry, seq: 1, wireBytes: Data([0xA1, 0x02, 1, 0, 0]))
        let p2 = TxPacket(priority: .p2PreemptibleMap, seq: 2, wireBytes: Data([0xA1, 0x03, 2, 0, 0]))
        let p1Next = TxPacket(priority: .p1LatestTelemetry, seq: 3, wireBytes: Data([0xA1, 0x02, 3, 0, 0]))

        source.queue = [p1, p1Next, p2]
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 1_000))
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_200))
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_400))
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 2_100))
        XCTAssertEqual(sdk.sentPayloads.last, Data(p1Next.wireBytes.base64EncodedString().utf8))

        monitor.recordMemoryWarning(nowMs: 3_000)
        let crit = monitor.evaluate(
            availableHeadroomBytes: 80 * 1024 * 1024, isInBackground: true, isLowPowerMode: true,
            thermalState: .serious, backgroundRefreshStatus: .available, nowMs: 3_100
        )
        XCTAssertTrue(crit.shouldPauseMapBitmapCache)

        let beforeCount = sdk.sentPayloads.count
        source.queue = [p2]
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 6_000))
        XCTAssertEqual(sdk.sentPayloads.count, beforeCount)
        XCTAssertEqual(sessionBridge.pausedMapFrameDrops, 1)
    }
}
