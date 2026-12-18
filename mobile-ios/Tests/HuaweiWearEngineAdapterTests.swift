import Foundation
import XCTest
@testable import NaviApp
import NaviCoreStub
import HuaweiWearEngineIos

private final class MockWearEngineSdkClient: WearEngineSdkClientProtocol {
    var onReceivePeerMessage: ((Data) -> Void)?
    var nextPingCode = WearEngineSdkErrorCode.success.rawValue
    var nextSendCode = WearEngineSdkErrorCode.messageSendSuccess.rawValue
    var holdSendCompletions = false; var appSwitchOpenedCount = 0; var appSwitchCanOpen = true
    var sentPayloads: [Data] = []; var pendingCompletions: [(Int) -> Void] = []
    var activeCalls = 0; var maxConcurrentCalls = 0

    func pingPeer(completion: @escaping (Int) -> Void) { completion(nextPingCode) }
    func sendP2pMessage(_ base64Utf8: Data, completion: @escaping (Int) -> Void) {
        activeCalls += 1; maxConcurrentCalls = max(maxConcurrentCalls, activeCalls)
        sentPayloads.append(base64Utf8)
        if holdSendCompletions {
            pendingCompletions.append { [weak self] code in
                self?.activeCalls = max(0, (self?.activeCalls ?? 1) - 1); completion(code)
            }
        } else {
            activeCalls = max(0, activeCalls - 1); completion(nextSendCode)
        }
    }
    func completeNextSend(code: Int) {
        guard !pendingCompletions.isEmpty else { return }
        pendingCompletions.removeFirst()(code)
    }
    func openHuaweiHealthForAppSwitch() -> Bool { appSwitchOpenedCount += 1; return appSwitchCanOpen }
}

final class HuaweiWearEngineAdapterTests: XCTestCase {
    private func makeCoreSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089", deviceToken: "ios-m1-i3-we",
            deviceProfileJson: #"{"model_id":"huawei.watch_fit5"}"#
        ))
    }

    func testHandlesAppSwitchWESErrorCode9AndMapsToHuaweiWeError() throws {
        let sdk = MockWearEngineSdkClient()
        sdk.nextSendCode = WearEngineSdkErrorCode.appSwitchRequired.rawValue // WESErrorCode = 9
        let bridge = WearEngineBridge(sdkClient: sdk, maxAppSwitchRetries: 2)
        var capturedErrors: [WearEngineBridgeError] = []
        bridge.onBridgeError = { capturedErrors.append($0) }

        let uwp = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 0x81, payload: Data(repeating: 0x05, count: 26)))
        _ = try bridge.sendUwpFrame(uwp, nowMs: 1_000)

        XCTAssertEqual(bridge.state, .awaitingAppSwitchRecovery)
        XCTAssertFalse(bridge.isTransferring, "WESErrorCode = 9 must immediately release 1-in-flight lock")
        XCTAssertEqual(sdk.appSwitchOpenedCount, 1)
        XCTAssertEqual(capturedErrors.last, .appSwitchRequired(code: 9))
        let localized = HuaweiAdapterErrorMapper.map(try XCTUnwrap(capturedErrors.last))
        XCTAssertEqual(localized.code, NaviErrorCode.huaweiWeError.rawValue)
        XCTAssertFalse(localized.titleVi.isEmpty)

        // Retry budget prevents infinite Huawei Health app-switch loops
        _ = try bridge.sendUwpFrame(uwp, nowMs: 2_000)
        XCTAssertEqual(sdk.appSwitchOpenedCount, 2)
        _ = try bridge.sendUwpFrame(uwp, nowMs: 3_000)
        XCTAssertEqual(sdk.appSwitchOpenedCount, 2, "Must cap automatic app-switch prompts at retry budget")
        XCTAssertEqual(capturedErrors.last, .appSwitchRetryBudgetExhausted)

        // Recovery after user finishes Huawei Health App-Switch
        sdk.nextPingCode = WearEngineSdkErrorCode.success.rawValue
        sdk.nextSendCode = WearEngineSdkErrorCode.messageSendSuccess.rawValue
        bridge.ping(nowMs: 4_000)
        XCTAssertEqual(bridge.state, .ready)
        _ = try bridge.sendUwpFrame(uwp, nowMs: 4_500)
        XCTAssertEqual(bridge.state, .ready)
    }

    func testMapsError30_40_47AndWatchdogStallToHuaweiUpdatingStuck() throws {
        let sdk = MockWearEngineSdkClient()
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000)
        var errors: [WearEngineBridgeError] = []
        bridge.onBridgeError = { errors.append($0) }
        let uwp = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 2, flags: 1, payload: Data(repeating: 0x01, count: 20)))

        for liteErr in [30, 40, 47] {
            sdk.nextSendCode = liteErr
            _ = try bridge.sendUwpFrame(uwp, nowMs: 1_000)
            let err = try XCTUnwrap(errors.last)
            XCTAssertEqual(err.catalogCode, .huaweiUpdatingStuck)
            XCTAssertEqual(HuaweiAdapterErrorMapper.map(err).code, NaviErrorCode.huaweiUpdatingStuck.rawValue)
            bridge.resetStuckSession(nowMs: 1_100)
        }

        // Stall watchdog > forceUnlockMs (2000ms) -> force unlock + HUAWEI_UPDATING_STUCK
        sdk.holdSendCompletions = true
        _ = try bridge.sendUwpFrame(uwp, nowMs: 10_000)
        XCTAssertTrue(bridge.isTransferring)
        XCTAssertNil(bridge.evaluateWatchdog(nowMs: 11_999))

        let stuck = bridge.evaluateWatchdog(nowMs: 12_000)
        XCTAssertEqual(stuck, .updatingStuck(stalledMs: 2_000))
        XCTAssertFalse(bridge.isTransferring)
        XCTAssertEqual(bridge.state, .updatingStuck)
        XCTAssertEqual(bridge.stuckRecoveryCount, 4)
        XCTAssertEqual(HuaweiAdapterErrorMapper.map(try XCTUnwrap(stuck)).code, NaviErrorCode.huaweiUpdatingStuck.rawValue)

        bridge.resetStuckSession(nowMs: 12_500)
        XCTAssertEqual(bridge.state, .ready)

        // Stale completion callback from stalled transfer MUST be fenced out
        let staleCompletionCount = sdk.pendingCompletions.count
        XCTAssertEqual(staleCompletionCount, 1)
        _ = try bridge.sendUwpFrame(uwp, nowMs: 13_000)
        XCTAssertTrue(bridge.isTransferring)
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue) // stale callback #1
        XCTAssertTrue(bridge.isTransferring, "Stale completion from timed-out send must not unlock active transfer")
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue) // fresh callback #2
        XCTAssertFalse(bridge.isTransferring)
    }

    func testForbidsSendFileAndOversizedBase64Payloads() throws {
        let sdk = MockWearEngineSdkClient()
        let bridge = WearEngineBridge(sdkClient: sdk, maxBase64Chars: 1_024)
        let small = Data([0xA1, 0x02, 0x01, 0x00, 0x00])

        XCTAssertThrowsError(try bridge.sendUwpFrame(small, mode: .fileTransfer, nowMs: 1_000)) { err in
            XCTAssertEqual(err as? WearEngineBridgeError, .fileTransferForbidden)
            XCTAssertEqual(HuaweiAdapterErrorMapper.map(err).code, NaviErrorCode.huaweiWeError.rawValue)
        }
        XCTAssertThrowsError(try bridge.validateTransferMode(.fileTransfer)) { err in
            XCTAssertEqual(err as? WearEngineBridgeError, .fileTransferForbidden)
        }

        // 800 raw bytes -> 1068 Base64 chars > 1024 limit -> must reject
        let oversized = Data(repeating: 0x7F, count: 800)
        XCTAssertThrowsError(try bridge.sendUwpFrame(oversized, nowMs: 1_100)) { err in
            guard case .payloadTooLarge(let chars, let limit) = err as? WearEngineBridgeError else {
                return XCTFail("Expected payloadTooLarge, got \(err)")
            }
            XCTAssertGreaterThan(chars, limit)
        }
        XCTAssertEqual(sdk.sentPayloads.count, 0)
    }

    func testStrictOneInFlightAndSixtyMinuteSoak3600TicksWithCoreSession() throws {
        let session = try makeCoreSession()
        let sdk = MockWearEngineSdkClient()
        sdk.holdSendCompletions = true
        let bridge = WearEngineBridge(sdkClient: sdk, forceUnlockMs: 2_000)
        let monitor = BgHealthMonitor(physicalMemoryBytes: 4_000_000_000)
        let sessionBridge = HuaweiUwpSessionBridge(coreSession: session, wearBridge: bridge, healthMonitor: monitor)
        _ = try session.startTrip(routeIndex: 0)

        // Verify strict 1-in-flight & P0-priority latest-only slot under overlapping burst
        let f1 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 1, flags: 1, payload: Data([1, 2, 3])))
        let fP0 = try encodeUwpFrame(frame: UwpFrame(msgType: 0x06, seq: 2, flags: 1, payload: Data([4, 5, 6])))
        let fP1Late = try encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: 3, flags: 1, payload: Data([7, 8, 9])))
        XCTAssertEqual(try bridge.sendUwpFrame(f1, isCriticalP0: false, nowMs: 1_000), .dispatched(base64Chars: f1.base64EncodedString().count))
        XCTAssertEqual(try bridge.sendUwpFrame(f1, isCriticalP0: false, nowMs: 1_010), .queuedLatestOnly(replacedPrevious: false))
        XCTAssertEqual(try bridge.sendUwpFrame(fP0, isCriticalP0: true, nowMs: 1_020), .queuedLatestOnly(replacedPrevious: true))
        XCTAssertEqual(try bridge.sendUwpFrame(fP1Late, isCriticalP0: false, nowMs: 1_030), .queuedLatestOnly(replacedPrevious: false))
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertEqual(sdk.sentPayloads.last, Data(fP0.base64EncodedString().utf8), "P0 must not be overwritten by later P1")
        sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
        XCTAssertFalse(bridge.isTransferring)

        var nowMs: UInt64 = 10_000
        for tick in 0..<3_600 {
            nowMs += 1_000
            session.pushSensorSample(sample: SensorSample(
                timestampMs: nowMs, lat: 10.7769, lon: 106.7009, accuracyM: 4,
                dopplerSpeedMps: 11.0, bearingDeg: 45, accelVar: 0.2, gyroNorm: 0.1, pressureHpa: 1012
            ))
            // Inject bursty P1 + occasional P0 CallAlert while in-flight
            if tick % 120 == 0 {
                session.pushIncomingCall(call: CallAlertInput(
                    callId: UInt16((tick / 120) + 1), appId: 1, callerName: "Zalo Test",
                    isRinging: true, isEnded: false, isVideoCall: false
                ))
            }
            _ = try sessionBridge.pumpNextFrame(nowMs: nowMs)
            // Complete async delivery with occasional WESErrorCode = 9 or watchdog stall
            if tick % 900 == 450 {
                sdk.completeNextSend(code: WearEngineSdkErrorCode.appSwitchRequired.rawValue)
                sdk.nextPingCode = WearEngineSdkErrorCode.success.rawValue
                bridge.ping(nowMs: nowMs + 100)
            } else if tick % 900 == 700 {
                _ = bridge.evaluateWatchdog(nowMs: nowMs + 2_100)
                bridge.resetStuckSession(nowMs: nowMs + 2_200)
                sdk.pendingCompletions.removeAll()
                sdk.activeCalls = 0
            } else {
                sdk.completeNextSend(code: WearEngineSdkErrorCode.messageSendSuccess.rawValue)
            }
        }
        XCTAssertEqual(bridge.maxObservedInFlight, 1)
        XCTAssertLessThanOrEqual(sdk.maxConcurrentCalls, 1)
        XCTAssertGreaterThan(sdk.sentPayloads.count, 3_000)
        XCTAssertTrue(sdk.sentPayloads.allSatisfy { $0.count <= 1_024 })

        // Incoming Base64 0x05 WatchEvent (detach = 9) feeds NaviCoreSession.handleWatchBytes
        let detachUwp = try encodeUwpFrame(
            frame: UwpFrame(msgType: 0x05, seq: 9, flags: 0, payload: Data([1, 0, 9, 0, 0, 0, 0, 75, 60]))
        )
        sdk.onReceivePeerMessage?(Data(detachUwp.base64EncodedString().utf8))
        XCTAssertTrue(session.getTripSnapshot().watchDetached)
    }

    func testBgHealthMonitorRam4To6GBPressureRefreshDeniedAndWarningStormSoak() throws {
        // 4 GB iPhone under background + low headroom + memory warning -> critical throttle 0.5 Hz
        let monitor4 = BgHealthMonitor(physicalMemoryBytes: 4_000_000_000)
        XCTAssertEqual(monitor4.ramTier, .constrained4GB)
        monitor4.recordPeerHeartbeat(nowMs: 1_000)
        let fg4 = monitor4.evaluate(
            availableHeadroomBytes: 350 * 1024 * 1024, isInBackground: false, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 2_000
        )
        XCTAssertEqual(fg4.severity, .advisory)
        XCTAssertEqual(fg4.recommendedP2pHz, 1.0)
        XCTAssertNotNil(fg4.advisoryTitleVi)

        monitor4.recordMemoryWarning(nowMs: 18_000)
        let crit4 = monitor4.evaluate(
            availableHeadroomBytes: 85 * 1024 * 1024, isInBackground: true, isLowPowerMode: true,
            thermalState: .serious, backgroundRefreshStatus: .available, nowMs: 20_000
        )
        XCTAssertEqual(crit4.severity, .critical)
        XCTAssertTrue(crit4.shouldPauseMapBitmapCache)
        XCTAssertEqual(crit4.recommendedP2pHz, 0.5)
        XCTAssertEqual(crit4.suggestedCatalogCode, .huaweiWeError)
        XCTAssertEqual(HuaweiAdapterErrorMapper.map(crit4)?.code, NaviErrorCode.huaweiWeError.rawValue)

        // 6 GB iPhone with Background App Refresh denied -> OEM_ASSOCIATED_LAUNCH_DENIED
        let monitor6 = BgHealthMonitor(physicalMemoryBytes: 6_000_000_000)
        XCTAssertEqual(monitor6.ramTier, .moderate6GB)
        let denied6 = monitor6.evaluate(
            availableHeadroomBytes: 420 * 1024 * 1024, isInBackground: true, isLowPowerMode: false,
            thermalState: .fair, backgroundRefreshStatus: .denied, nowMs: 5_000
        )
        XCTAssertEqual(denied6.suggestedCatalogCode, .oemAssociatedLaunchDenied)
        XCTAssertEqual(HuaweiAdapterErrorMapper.map(denied6)?.code, NaviErrorCode.oemAssociatedLaunchDenied.rawValue)

        // 8 GB+ iPhone healthy foreground -> healthy @ 2.0 Hz
        let monitor8 = BgHealthMonitor(physicalMemoryBytes: 8_589_934_592)
        XCTAssertEqual(monitor8.ramTier, .abundant8GBPlus)
        let ok8 = monitor8.evaluate(
            availableHeadroomBytes: 900 * 1024 * 1024, isInBackground: false, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: 5_000
        )
        XCTAssertEqual(ok8.severity, .healthy)
        XCTAssertEqual(ok8.recommendedP2pHz, 2.0)
        XCTAssertFalse(ok8.shouldPauseMapBitmapCache)

        // Memory warning storm soak (500 warnings) + cooldown recovery
        var t: UInt64 = 100_000
        for _ in 0..<500 {
            t += 100
            monitor4.recordMemoryWarning(nowMs: t)
        }
        XCTAssertLessThanOrEqual(monitor4.recentMemoryWarningCount, 64)
        monitor4.recordPeerHeartbeat(nowMs: t + 120_000)
        let recovered = monitor4.evaluate(
            availableHeadroomBytes: 400 * 1024 * 1024, isInBackground: false, isLowPowerMode: false,
            thermalState: .nominal, backgroundRefreshStatus: .available, nowMs: t + 125_000
        )
        XCTAssertEqual(recovered.severity, .advisory)
        XCTAssertFalse(recovered.shouldPauseMapBitmapCache)
    }
}
