import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import NaviApp
import NaviCoreStub

final class OnboardingAndErrorTests: XCTestCase {
    private func repoRootURL(filePath: StaticString = #filePath) -> URL {
        URL(fileURLWithPath: "\(filePath)")
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // mobile-ios
            .deletingLastPathComponent() // repo root
    }

    func testErrorCatalogMatchesFrozenContract31Of31() throws {
        let contractURL = repoRootURL()
            .appendingPathComponent("contracts/errors/error_catalog.json")
        let contractData = try Data(contentsOf: contractURL)
        let contractCatalog = try NaviErrorCatalog(data: contractData)

        let bundled = NaviErrorCatalog.shared
        XCTAssertEqual(bundled.schemaVersion, "1.0.0")
        XCTAssertEqual(bundled.locale, "vi-VN")
        XCTAssertEqual(bundled.count, 31)
        XCTAssertEqual(NaviErrorCode.allCases.count, 31)
        XCTAssertEqual(contractCatalog.count, 31)

        for code in NaviErrorCode.allCases {
            let bundledEntry = bundled.resolve(code)
            let contractEntry = contractCatalog.resolve(code)
            XCTAssertEqual(bundledEntry, contractEntry, "Catalog mismatch for \(code.rawValue)")
            XCTAssertFalse(bundledEntry.titleVi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(bundledEntry.messageVi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(bundledEntry.actionVi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(bundledEntry.ctaVi.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertFalse(bundledEntry.titleVi.contains(code.rawValue))
        }
    }

    func testSwiftStubMirrorMatchesCanonicalSimMock() throws {
        let root = repoRootURL()
        for fileName in ["NaviCoreMockTypes.swift", "NaviCoreMock.swift"] {
            let canonicalURL = root.appendingPathComponent("sim-mock/navi-mock-core/SwiftStub/\(fileName)")
            let mirrorURL = root.appendingPathComponent("mobile-ios/Stubs/NaviCoreStub/\(fileName)")
            let canonical = try String(contentsOf: canonicalURL, encoding: .utf8)
                .replacingOccurrences(of: "\r\n", with: "\n")
            let mirror = try String(contentsOf: mirrorURL, encoding: .utf8)
                .replacingOccurrences(of: "\r\n", with: "\n")
            XCTAssertEqual(mirror, canonical, "SwiftStub mirror drifted from sim-mock for \(fileName)")
        }
    }

    func testAll17CoreNaviErrorsResolveToLocalizedVietnamese() {
        let expected: [(NaviError, NaviErrorCode)] = [
            (.routeNoPath, .routeNoPath),
            (.netServerError, .netServerError),
            (.netRateLimited, .netRateLimited),
            (.netTimeout, .netTimeout),
            (.netTlsOrHttpError, .netTlsOrHttpError),
            (.bleAuthKeyRejected, .bleAuthKeyRejected),
            (.bleAuthKeyMasked, .bleAuthKeyMasked),
            (.bleSessionHeldByCompanion, .bleSessionHeldByCompanion),
            (.bleQueueFull, .bleQueueFull),
            (.bleInstallPrepareTimeout, .bleInstallPrepareTimeout),
            (.watchAppOutdated, .watchAppOutdated),
            (.watchMapRenderError, .watchMapRenderError),
            (.invalidUwpFrame, .invalidUwpFrame),
            (.invalidDeviceProfile, .invalidDeviceProfile),
            (.invalidBleInput, .invalidBleInput),
            (.offlinePackCorrupt, .offlinePackCorrupt),
            (.authSessionExpired, .authSessionExpired),
        ]
        XCTAssertEqual(expected.count, 17)
        for (coreErr, code) in expected {
            let resolved = NaviErrorCatalog.shared.resolve(coreError: coreErr)
            XCTAssertEqual(resolved.code, code.rawValue)
            XCTAssertFalse(resolved.titleVi.isEmpty)
            XCTAssertFalse(resolved.actionVi.isEmpty)
        }
    }

    func testUnknownAndUrlErrorsNeverExposeRawSystemStrings() {
        let catalog = NaviErrorCatalog.shared

        let timeout = catalog.resolve(urlError: URLError(.timedOut))
        XCTAssertEqual(timeout.code, NaviErrorCode.netTimeout.rawValue)
        XCTAssertTrue(timeout.fallbackOffline)
        XCTAssertFalse(timeout.messageVi.contains(URLError.errorDomain))

        let offline = catalog.resolve(urlError: URLError(.notConnectedToInternet))
        XCTAssertEqual(offline.code, NaviErrorCode.netTimeout.rawValue)
        XCTAssertFalse(offline.titleVi.contains("Error Domain"))

        let tls = catalog.resolve(urlError: URLError(.serverCertificateUntrusted))
        XCTAssertEqual(tls.code, NaviErrorCode.netTlsOrHttpError.rawValue)
        XCTAssertFalse(tls.messageVi.contains(URLError.errorDomain))

        let unknown = catalog.resolve(rawCode: "UNEXPECTED_SDK_999")
        XCTAssertEqual(unknown.code, NaviErrorCode.netTlsOrHttpError.rawValue)
        XCTAssertFalse(unknown.titleVi.contains("UNEXPECTED_SDK_999"))
        XCTAssertFalse(unknown.messageVi.contains("UNEXPECTED_SDK_999"))

        let search429 = catalog.resolve(httpStatus: 429, apiErrorCode: nil, isSearch: true)
        XCTAssertEqual(search429.code, NaviErrorCode.searchRateLimited.rawValue)
        XCTAssertTrue(search429.fallbackOffline)

        let wrappedResult: Result<String, LocalizedNaviError> = .failure(search429)
        if case .failure(let err) = wrappedResult {
            XCTAssertEqual(catalog.resolve(error: err), search429)
        }
    }

    @MainActor
    func testZeroBlockerOfflineOnboardingPassesInAirplaneMode() {
        let store = InMemoryOnboardingStore()
        let vm = OnboardingViewModel(store: store, isOfflineMode: true)

        XCTAssertTrue(OnboardingLayoutSpec.policySummaryOfflineOnly)
        XCTAssertGreaterThanOrEqual(vm.policySections.count, 3)
        XCTAssertFalse(vm.isCompleted)
        XCTAssertFalse(vm.canContinue)
        XCTAssertFalse(vm.completeOnboarding(), "Must require explicit policy acceptance first")

        vm.openOfflinePolicySheet()
        XCTAssertTrue(vm.isPolicySheetPresented)

        vm.togglePolicyAcceptance()
        XCTAssertTrue(vm.isPolicyAccepted)
        XCTAssertTrue(vm.canContinue)

        XCTAssertTrue(vm.completeOnboarding(), "Must complete 100% offline in Airplane Mode")
        XCTAssertTrue(vm.isCompleted)
        XCTAssertTrue(store.hasAcceptedOnboarding)

        let relaunched = OnboardingViewModel(store: store, isOfflineMode: true)
        XCTAssertTrue(relaunched.isCompleted)
    }

    @MainActor
    func testOnboardingLayoutEnforces44PtAndDynamicType200Percent() {
        XCTAssertGreaterThanOrEqual(OnboardingLayoutSpec.minTapTargetPt, 44.0)
        XCTAssertTrue(OnboardingLayoutSpec.supportsDynamicType200Percent)

        let vm = OnboardingViewModel(store: InMemoryOnboardingStore(), isOfflineMode: true)
        let content = OnboardingContentView(viewModel: vm, onCompleted: {})

        let compactHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium
        compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: content.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(compactSize.height, 100)
        XCTAssertGreaterThan(a11ySize.height, compactSize.height, "Dynamic Type 200% must expand vertical layout cleanly")
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)
    }

    @MainActor
    func testErrorBannerViewRendersAtDynamicType200Percent() {
        let sample = NaviErrorCatalog.shared.resolve(.bleInstallPrepareTimeout)
        let banner = ErrorBannerView(error: sample, onPrimaryAction: {})

        let compactHost = UIHostingController(rootView: banner.environment(\.dynamicTypeSize, .medium))
        compactHost.traitOverrides.preferredContentSizeCategory = .medium
        compactHost.updateTraitsIfNeeded()
        let compactSize = compactHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        let a11yHost = UIHostingController(rootView: banner.environment(\.dynamicTypeSize, .accessibility5))
        a11yHost.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        a11yHost.updateTraitsIfNeeded()
        let a11ySize = a11yHost.sizeThatFits(in: CGSize(width: CGFloat(320), height: CGFloat.greatestFiniteMagnitude))

        XCTAssertGreaterThan(a11ySize.height, compactSize.height)
        XCTAssertLessThanOrEqual(a11ySize.width, 320.5)
    }
}
