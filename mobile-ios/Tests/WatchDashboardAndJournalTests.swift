import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import NaviApp
import NaviCoreStub

final class WatchDashboardAndJournalTests: XCTestCase {
    private func makeCoreSession() throws -> NaviCoreSession {
        try NaviCoreSession(config: SessionConfig(
            apiBaseUrl: "http://127.0.0.1:8089",
            deviceToken: "ios-m1-i2-watch",
            deviceProfileJson: #"{"model_id":"xiaomi.band9pro"}"#
        ))
    }

    func testWatchAppearanceClampsInInitAndPostInitMutationsPerTokensJson() {
        XCTAssertEqual(WatchAppearanceSpec.minClockFontPt, 24.0)
        XCTAssertEqual(WatchAppearanceSpec.maxClockFontPt, 36.0)
        XCTAssertEqual(WatchAppearanceSpec.minStreetFontPt, 18.0)
        XCTAssertEqual(WatchAppearanceSpec.maxStreetFontPt, 30.0)
        XCTAssertEqual(WatchAppearanceSpec.minRouteStrokePt, 4.0)

        var cfg = WatchAppearanceConfig(
            uiStyle: .visualMap, powerMode: .autoEco, rotationDeg: .deg90,
            clockFontPt: 10.0, streetFontPt: 6.0, routeStrokeWidthPt: 0.5,
            routeColor: .blue, vehicleIcon: .motorcycle, zoomLevel: .medium,
            alertDistanceM: 35, safeAreaInsetPt: -12.0
        )
        XCTAssertEqual(cfg.clockFontPt, 24.0)
        XCTAssertEqual(cfg.streetFontPt, 18.0)
        XCTAssertEqual(cfg.routeStrokeWidthPt, 4.0)
        XCTAssertEqual(cfg.alertDistanceM, 100)
        XCTAssertEqual(cfg.safeAreaInsetPt, 4.0)
        XCTAssertFalse(cfg.speedometerPlus5Pct)

        // Post-init direct mutation MUST still clamp via didSet
        cfg.clockFontPt = 120.0
        cfg.streetFontPt = 90.0
        cfg.routeStrokeWidthPt = 30.0
        cfg.alertDistanceM = 999
        cfg.safeAreaInsetPt = 200.0
        XCTAssertEqual(cfg.clockFontPt, 36.0)
        XCTAssertEqual(cfg.streetFontPt, 30.0)
        XCTAssertEqual(cfg.routeStrokeWidthPt, 7.0)
        XCTAssertEqual(cfg.alertDistanceM, 300)
        XCTAssertEqual(cfg.safeAreaInsetPt, 28.0)
    }

    @MainActor
    func testWatchDashboardPresetsHapticMatrixAndDynamicType200Percent() throws {
        let vm = WatchDashboardViewModel(coreSession: try makeCoreSession())

        vm.setUiStyle(.hud3DLane)
        XCTAssertEqual(vm.appearance.uiStyle, .hud3DLane)
        vm.setRouteColor(.orange)
        XCTAssertEqual(vm.appearance.routeColor, .orange)
        vm.adjustStreetFont(delta: -50)
        XCTAssertEqual(vm.appearance.streetFontPt, WatchAppearanceSpec.minStreetFontPt)

        vm.applyHapticPreset(.speedCamOnly)
        XCTAssertEqual(vm.hapticMatrix.preset, .speedCamOnly)
        XCTAssertFalse(vm.hapticMatrix.turnsEnabled)
        XCTAssertTrue(vm.hapticMatrix.speedcamEnabled)

        vm.updateHapticFlags(turns: true)
        XCTAssertTrue(vm.hapticMatrix.turnsEnabled)
        vm.updateHapticCooldown(seconds: 3)
        XCTAssertEqual(vm.hapticMatrix.cooldownS, WatchHapticSpec.minCooldownSeconds)
        vm.updateHapticStrength(level: 9)
        XCTAssertEqual(vm.hapticMatrix.strengthLevel, WatchHapticSpec.maxStrengthLevel)

        let content = WatchDashboardContentView(viewModel: vm)
        let compactHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium; compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(a11ySize.height, compactSize.height)
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)
    }

    @MainActor
    func testRideJournalSqliteViewModelGpxValidationAndDynamicType200Percent() throws {
        let dbURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("navi_ride_journal_\(UUID().uuidString).sqlite")
        defer { try? FileManager.default.removeItem(at: dbURL) }

        let store = try SQLiteRideJournalStore(databaseURL: dbURL)
        defer { store.close() }
        let vm = RideJournalViewModel(store: store)
        let now = Date(timeIntervalSince1970: 1_766_000_000)

        let recentRide = RideRecord(
            id: "ride-recent", title: "Thủ Đức → Quận 1 & Cà phê",
            startedAt: now.addingTimeInterval(-1_800), endedAt: now,
            distanceKm: 12.4, movingSeconds: 1_500, stoppedSeconds: 300,
            avgSpeedKph: 29.8, maxSpeedKph: 52.0, speedCamsPassed: 3,
            estimatedFuelLiters: 0.28, estimatedEnergyKwh: 0.41,
            waypoints: [
                RideWaypoint(lat: 10.8712, lon: 106.7689, timestamp: now.addingTimeInterval(-1_800)),
                RideWaypoint(lat: .nan, lon: 106.7, timestamp: now),
                RideWaypoint(lat: 10.7769, lon: 106.7009, timestamp: now),
            ]
        )
        let oldRide = RideRecord(
            id: "ride-old", title: "Chuyến 45 ngày trước",
            startedAt: now.addingTimeInterval(-45 * 86_400), endedAt: now.addingTimeInterval(-45 * 86_400 + 600),
            distanceKm: 5.0, movingSeconds: 500, stoppedSeconds: 100,
            avgSpeedKph: 30.0, maxSpeedKph: 45.0, speedCamsPassed: 0,
            estimatedFuelLiters: 0.11, estimatedEnergyKwh: 0.18, waypoints: []
        )

        vm.recordCompletedRide(recentRide)
        vm.recordCompletedRide(oldRide)
        XCTAssertEqual(vm.rides.count, 2)

        vm.pruneOldRides(days: 30, referenceDate: now)
        XCTAssertEqual(vm.rides.map(\.id), ["ride-recent"])
        XCTAssertEqual(vm.rides.first?.waypoints.count, 2, "NaN waypoint must be filtered before SQLite JSON persistence")

        let pin = ParkedVehiclePin(lat: 10.7769, lon: 106.7009, savedAt: now, noteVi: "Bãi xe tầng hầm B1")
        vm.saveParkedPin(pin)
        XCTAssertEqual(vm.parkedPin, pin)

        let persistedRide = try XCTUnwrap(vm.rides.first)
        vm.exportGpx(for: persistedRide)
        let gpx = try XCTUnwrap(vm.lastExportedGpx)
        XCTAssertTrue(gpx.contains("<gpx version=\"1.1\" creator=\"Navi\""))
        XCTAssertTrue(gpx.contains("Thủ Đức → Quận 1 &amp; Cà phê"))
        XCTAssertTrue(gpx.contains("<trkpt lat=\"10.871200\" lon=\"106.768900\">"))
        XCTAssertFalse(gpx.contains("nan"))

        let content = RideJournalContentView(viewModel: vm)
        let compactHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium; compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge; a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(a11ySize.height, compactSize.height)
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)

        vm.clearParkedPin()
        XCTAssertNil(vm.parkedPin)
        vm.clearAllRides()
        XCTAssertTrue(vm.rides.isEmpty)
    }
}
