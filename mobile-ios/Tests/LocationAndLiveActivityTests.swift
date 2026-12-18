import CoreLocation
import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import NaviApp
import NaviCoreStub

private final class MockLocationSensorDriver: LocationSensorDriverProtocol {
    private(set) var isRunning = false
    private var sampleHandler: (@MainActor (SensorSample) -> Void)?
    private var invalidFixHandler: (@MainActor () -> Void)?

    func start(
        onSample: @escaping @MainActor (SensorSample) -> Void,
        onInvalidFix: @escaping @MainActor () -> Void
    ) {
        isRunning = true
        sampleHandler = onSample
        invalidFixHandler = onInvalidFix
    }

    func stop() {
        isRunning = false
        sampleHandler = nil
        invalidFixHandler = nil
    }

    @MainActor func emit(_ sample: SensorSample) { sampleHandler?(sample) }
    @MainActor func emitInvalidFix() { invalidFixHandler?() }
}

private final class MockLiveActivityManager: LiveActivityManaging {
    private(set) var startedAttributes: NaviTripActivityAttributes?
    private(set) var updatedStates: [NaviTripActivityState] = []
    private(set) var endCount = 0

    func start(attributes: NaviTripActivityAttributes, initialState: NaviTripActivityState) {
        startedAttributes = attributes
        updatedStates.append(initialState)
    }

    func update(state: NaviTripActivityState) {
        guard startedAttributes != nil else { return }
        updatedStates.append(state)
    }

    func end() {
        guard startedAttributes != nil else { return }
        startedAttributes = nil
        endCount += 1
    }
}

private final class MockSpeechSynthesizer: SpeechSynthesizing {
    private(set) var spokenUtterances: [(text: String, language: String)] = []
    private(set) var stopCount = 0

    func speak(text: String, language: String) { spokenUtterances.append((text, language)) }
    func stopSpeaking() { stopCount += 1 }
}

final class LocationAndLiveActivityTests: XCTestCase {
    private func makeCoreSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-m1-i2-test",
            deviceProfileJson: #"{"model_id":"xiaomi.band9"}"#
        ))
    }

    func testLocationConverterRejectsNegativeAccuracyAndConvertsUnits() {
        let invalidLoc = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 10.77, longitude: 106.70),
            altitude: 0, horizontalAccuracy: -1.0, verticalAccuracy: -1.0,
            course: -1.0, speed: -1.0, timestamp: Date(timeIntervalSince1970: 1_700_000_000)
        )
        XCTAssertNil(NativeIOSLocationSensorDriver.convertLocation(invalidLoc, pressureHpa: nil, accelVar: nil, gyroNorm: nil))

        let validLoc = CLLocation(
            coordinate: CLLocationCoordinate2D(latitude: 10.7769, longitude: 106.7009),
            altitude: 5, horizontalAccuracy: 8.0, verticalAccuracy: 4.0,
            course: -1.0, speed: -1.0, timestamp: Date(timeIntervalSince1970: 1_700_000_000)
        )
        let sample = NativeIOSLocationSensorDriver.convertLocation(validLoc, pressureHpa: NativeIOSLocationSensorDriver.kPaToHpa(101.325), accelVar: 0.25, gyroNorm: 0.1)
        XCTAssertEqual(sample?.accuracyM, 8.0)
        XCTAssertNil(sample?.dopplerSpeedMps)
        XCTAssertNil(sample?.bearingDeg)
        XCTAssertEqual(sample?.pressureHpa ?? 0, 1013.25, accuracy: 0.01)
        XCTAssertEqual(NativeIOSLocationSensorDriver.rollingVarianceMps2([1.0, 1.0, 1.0]) ?? -1, 0.0, accuracy: 0.0001)
        XCTAssertGreaterThan(NativeIOSLocationSensorDriver.rollingVarianceMps2([0.0, 2.0, 4.0]) ?? 0, 1.0)
    }

    @MainActor
    func testBackgroundLocationServiceForwardsSamplesHandlesInvalidFixAndRecovers() throws {
        let core = try makeCoreSession()
        _ = try core.startTrip(routeIndex: 0)
        let driver = MockLocationSensorDriver()
        let liveActivity = MockLiveActivityManager()
        let speech = MockSpeechSynthesizer()
        let voice = VietnameseVoiceNavigator(synthesizer: speech, minCooldownSeconds: 8.0)
        let service = BackgroundLocationService(coreSession: core, driver: driver, liveActivity: liveActivity, voiceNavigator: voice)

        service.startTracking(tripId: 1, routeTitle: "189/11 Hoàng Cầm")
        XCTAssertTrue(driver.isRunning)
        XCTAssertEqual(liveActivity.startedAttributes?.tripId, 1)

        // Invalid GNSS fix surfaces GNSS_SIGNAL_WEAK without forwarding garbage sample
        driver.emitInvalidFix()
        XCTAssertEqual(service.sampleCount, 0)
        XCTAssertEqual(service.gnssBannerError?.code, NaviErrorCode.gnssSignalWeak.rawValue)

        // Valid GNSS fix clears weak banner and forwards telemetry into Core
        driver.emit(SensorSample(
            timestampMs: 1_000, lat: 10.7769, lon: 106.7009, accuracyM: 6.5,
            dopplerSpeedMps: 10.0, bearingDeg: 90.0, accelVar: 0.15, gyroNorm: 0.08, pressureHpa: 1011.4
        ))
        XCTAssertEqual(service.sampleCount, 1)
        XCTAssertNil(service.gnssBannerError)
        XCTAssertNotNil(core.pollNextTxFrame(nowMs: 1_000))

        // Tunnel weak accuracy (> 35m) triggers GNSS_SIGNAL_WEAK
        driver.emit(SensorSample(
            timestampMs: 2_000, lat: 10.7775, lon: 106.7015, accuracyM: 48.0,
            dopplerSpeedMps: 8.0, bearingDeg: 90.0, accelVar: 0.2, gyroNorm: 0.1, pressureHpa: 1011.8
        ))
        XCTAssertEqual(service.gnssBannerError?.code, NaviErrorCode.gnssSignalWeak.rawValue)

        service.stopTracking()
        XCTAssertFalse(driver.isRunning)
        XCTAssertEqual(liveActivity.endCount, 1)
        XCTAssertGreaterThanOrEqual(speech.stopCount, 1)
    }

    @MainActor
    func testVietnameseVoiceNavigatorMatchesUwpManeuverCodesAndCooldown() {
        // Verify exact UWP-NAV v1 schema.json maneuver codes (3=Left, 6=Right, 8=UTurnL, 10=Roundabout, 14=Arrive, 15=WalkLastMile)
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 3), "Rẽ trái")
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 6), "Rẽ phải")
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 8), "Quay đầu trái")
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 10), "Vào vòng xuyến")
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 14), "Sắp đến điểm đến")
        XCTAssertEqual(UwpManeuverGuide.phraseVi(for: 15), "Đi bộ đoạn cuối")
        XCTAssertEqual(UwpManeuverGuide.sfSymbol(for: 3), "arrow.turn.up.left")
        XCTAssertEqual(UwpManeuverGuide.sfSymbol(for: 6), "arrow.turn.up.right")

        var now = Date(timeIntervalSince1970: 1_700_000_000)
        let synth = MockSpeechSynthesizer()
        let voice = VietnameseVoiceNavigator(synthesizer: synth, minCooldownSeconds: 10.0) { now }

        let idleSnap = TripSnapshot(
            state: .idle, tripId: 0, snappedLat: 10.77, snappedLon: 106.70, headingDeg: 0,
            speedKphX10: 0, speedLimitKph: 50, speedLimitVerified: false, camType: 0, camDistM: 0,
            zoneFlags: 0, maneuverId: 3, maneuverDistM: 180, etaMin: 0, totalRemHm: 0, streetName: "Test", watchDetached: false
        )
        voice.announceIfNeeded(snapshot: idleSnap)
        XCTAssertTrue(synth.spokenUtterances.isEmpty)

        let leftSnap = TripSnapshot(
            state: .navigating, tripId: 1, snappedLat: 10.7769, snappedLon: 106.7009, headingDeg: 90,
            speedKphX10: 420, speedLimitKph: 50, speedLimitVerified: true, camType: 2, camDistM: 240,
            zoneFlags: 0x01, maneuverId: 3, maneuverDistM: 180, etaMin: 12, totalRemHm: 48,
            streetName: "189/11 Hoàng Cầm", watchDetached: false
        )
        voice.announceIfNeeded(snapshot: leftSnap)
        XCTAssertEqual(synth.spokenUtterances.count, 1)
        XCTAssertEqual(synth.spokenUtterances[0].language, "vi-VN")
        XCTAssertTrue(synth.spokenUtterances[0].text.contains("Rẽ trái"))
        XCTAssertTrue(synth.spokenUtterances[0].text.contains("Hoàng Cầm"))

        now = now.addingTimeInterval(2.0)
        voice.announceIfNeeded(snapshot: leftSnap)
        XCTAssertEqual(synth.spokenUtterances.count, 1)

        now = now.addingTimeInterval(11.0)
        let policeSnap = TripSnapshot(
            state: .navigating, tripId: 1, snappedLat: 10.78, snappedLon: 106.71, headingDeg: 90,
            speedKphX10: 450, speedLimitKph: 50, speedLimitVerified: true, camType: 4, camDistM: 150,
            zoneFlags: 0, maneuverId: 6, maneuverDistM: 120, etaMin: 10, totalRemHm: 40, streetName: "", watchDetached: false
        )
        voice.announceIfNeeded(snapshot: policeSnap)
        XCTAssertEqual(synth.spokenUtterances.count, 2)
        XCTAssertTrue(synth.spokenUtterances[1].text.contains("Rẽ phải"))
        XCTAssertFalse(synth.spokenUtterances[1].text.contains("vào "))
        XCTAssertFalse(synth.spokenUtterances[1].text.contains("giới hạn"))
    }

    @MainActor
    func testDynamicIslandPreviewRendersAtDynamicType200Percent() {
        let state = NaviTripActivityState(
            maneuverId: 3, maneuverDistM: 180, streetName: "189/11 Hoàng Cầm, Thủ Đức",
            speedKph: 38, speedLimitKph: 50, etaMin: 12, camType: 2, camDistM: 240, watchDetached: false
        )
        let preview = DynamicIslandPreviewView(state: state)
        let compactHost = UIHostingController(rootView: preview.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium; compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: preview.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(a11ySize.height, compactSize.height)
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)
    }
}
