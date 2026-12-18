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
            callbackQueue.asyncAfter(deadline: .now() + .microseconds(150)) { [weak self] in
                self?.lock.withLock { self?._activeCalls = max(0, (self?._activeCalls ?? 1) - 1) }
                completion(code)
            }
        } else {
            lock.withLock { _activeCalls = max(0, _activeCalls - 1) }
            completion(code)
        }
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
    func testDrainedPendingSlotUsesEnqueuedTimestampNotStaleFrame1Timestamp() throws {
        let sdk = ConcurrentMockWearEngineSdk()
        sdk.holdSendCompletions = true
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000)

        let f1 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([1, 2, 3])))
        let f2 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 2, flags: 1, payload: Data([4, 5, 6])))

        _ = try bridge.sendUwpFrame(f1, nowMs: 1_000)
        _ = try bridge.sendUwpFrame(f2, nowMs: 2_800)

        // Frame 1 completes at 2_900 ms and drains Frame 2 -> Frame 2 start must be >= 2_800 ms, NOT 1_000 ms
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertTrue(bridge.isTransferring)
        XCTAssertNil(bridge.evaluateWatchdog(nowMs: 3_050), "Drained Frame 2 must not falsely trip watchdog using Frame 1 timestamp")
        XCTAssertNil(bridge.evaluateWatchdog(nowMs: 4_799))

        let stuck = bridge.evaluateWatchdog(nowMs: 4_800)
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

        // Late completion from old fenced transfer MUST NOT flip awaitingAppSwitchRecovery back to ready
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertEqual(bridge.state, .awaitingAppSwitchRecovery)
    }

    func testConcurrentMultiThreadedSendAndWatchdogStressMaintainsStrictOneInFlight() throws {
        let sdk = ConcurrentMockWearEngineSdk()
        sdk.asyncMode = true
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000)
        let frame = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([9, 8, 7])))

        DispatchQueue.concurrentPerform(iterations: 160) { i in
            let ts = UInt64(10_000 + i * 5)
            if i % 5 == 0 {
                _ = bridge.evaluateWatchdog(nowMs: ts)
            } else {
                _ = try? bridge.sendUwpFrame(frame, isCriticalP0: (i % 11 == 0), nowMs: ts)
            }
            _ = bridge.state
            _ = bridge.isTransferring
        }

        // Wait briefly for in-flight async mock completions to drain
        let exp = expectation(description: "async sends settle")
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(80)) { exp.fulfill() }
        wait(for: [exp], timeout: 2.0)

        XCTAssertLessThanOrEqual(bridge.maxObservedInFlight, 1)
        XCTAssertLessThanOrEqual(sdk.maxConcurrentCalls, 1)
        XCTAssertGreaterThan(sdk.sentPayloads.count, 0)
    }

    func testBgHealthMonitorDetectsPeerStallOn6GBAnd8GBNotificationAndLiveHeadroom() throws {
        // 6 GB iPhone in background with healthy RAM but stalled Huawei Health heartbeat -> warning + HUAWEI_WE_ERROR
        let monitor6 = BgHealthMonitor(physicalMemoryBytes: 6_000_000_000)
        monitor6.recordPeerHeartbeat(nowMs: 1_000)
        let stalled6 = monitor6.evaluate(
            availableHeadroomBytes: 350 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 25_000
        )
        XCTAssertGreaterThanOrEqual(stalled6.severity, .warning)
        XCTAssertEqual(stalled6.suggestedCatalogCode, .huaweiWeError)
        XCTAssertNotNil(stalled6.advisoryTitleVi)

        // 8 GB iPhone in background with stalled Huawei Health heartbeat -> warning + HUAWEI_WE_ERROR + throttle <= 1 Hz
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

        // System memory warning notification updates count & triggers onAssessmentChanged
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

        // Ensure os_proc_available_memory path runs safely on iOS Simulator without crashing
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

        // First P1 dispatches at t=1_000; during 1 Hz cooldown (1_200/1_400), P2 must NOT overwrite deferred P1
        source.queue = [p1, p1Next, p2]
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 1_000))
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_200)) // queues p1Next
        XCTAssertNil(try sessionBridge.pumpNextFrame(nowMs: 1_400)) // p2 must not replace p1Next
        XCTAssertNotNil(try sessionBridge.pumpNextFrame(nowMs: 2_100)) // drains p1Next
        XCTAssertEqual(sdk.sentPayloads.last, Data(p1Next.wireBytes.base64EncodedString().utf8))

        // Under critical memory pressure (shouldPauseMapBitmapCache == true), P2 map frames MUST be dropped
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
