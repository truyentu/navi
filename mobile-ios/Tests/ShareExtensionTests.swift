import Foundation
import SwiftUI
import UIKit
import XCTest
@testable import NaviApp
import NaviCoreStub

private final class StubRedirectResolver: ShareRedirectResolving {
    let result: Result<URL, Error>
    private(set) var callCount = 0

    init(resolvedURL: URL) { self.result = .success(resolvedURL) }
    init(error: Error) { self.result = .failure(error) }

    func resolveShortLink(_ url: URL, maxHops: Int) async throws -> URL {
        callCount += 1
        return try result.get()
    }
}

private final class MockClipboardReader: ClipboardReading {
    var changeCount: Int
    var hasProbableURL: Bool
    private var _stringValue: String?
    private(set) var stringReadCount = 0

    var stringValue: String? {
        stringReadCount += 1
        return _stringValue
    }

    init(changeCount: Int = 1, hasProbableURL: Bool = true, stringValue: String? = nil) {
        self.changeCount = changeCount
        self.hasProbableURL = hasProbableURL
        self._stringValue = stringValue
    }

    func update(changeCount: Int, value: String?, hasProbableURL: Bool = true) {
        self.changeCount = changeCount
        self._stringValue = value
        self.hasProbableURL = hasProbableURL
    }
}

final class ShareExtensionTests: XCTestCase {
    func testExtractMapUrlFromZaloMessengerVnDomainsAndGeoScheme() {
        let handler = ShareLinkHandler()

        XCTAssertEqual(
            handler.extractSupportedUrl(from: "Quán ở đây (https://maps.app.goo.gl/AbCdEf12345)!"),
            "https://maps.app.goo.gl/AbCdEf12345"
        )
        XCTAssertEqual(
            handler.extractSupportedUrl(from: "Lộ trình https://www.google.com.vn/maps/dir/10.77,106.70/10.87,106.76"),
            "https://www.google.com.vn/maps/dir/10.77,106.70/10.87,106.76"
        )
        XCTAssertEqual(
            handler.extractSupportedUrl(from: "Vị trí https://maps.apple.com/?ll=10.7769,106.7009"),
            "https://maps.apple.com/?ll=10.7769,106.7009"
        )
        XCTAssertEqual(
            handler.extractSupportedUrl(from: "GEO:10.7769,106.7009?q=189%2F11"),
            "geo:10.7769,106.7009?q=189%2F11"
        )
        XCTAssertNil(handler.extractSupportedUrl(from: "Hẹn gặp lúc 7h tối nhé!"))
    }

    func testHandleSharedMultiWaypointAndPlaceSearchFallback() async {
        let handler = ShareLinkHandler()
        let url = "https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689"

        let result = await handler.handleSharedText(url)
        switch result {
        case .success(.multiWaypointRoute(let origin, let viaPoints, let destination, let sourceUrl)):
            XCTAssertEqual(origin, GeoPoint(lat: 10.7769, lon: 106.7009))
            XCTAssertTrue(viaPoints.isEmpty)
            XCTAssertEqual(destination, GeoPoint(lat: 10.8712, lon: 106.7689))
            XCTAssertEqual(sourceUrl, url)
        default:
            XCTFail("Expected multiWaypointRoute, got \(result)")
        }

        let fallbackHandler = ShareLinkHandler(parseShareLinkFn: { _ in throw NaviError.routeNoPath })
        let placeUrl = "https://www.google.com/maps/place/Com+Tam+Ba+Ghien/data=!4m2"
        let placeRes = await fallbackHandler.handleSharedText(placeUrl)
        XCTAssertEqual(placeRes, .success(.placeSearchFallback(query: "Com Tam Ba Ghien", sourceUrl: placeUrl)))
    }

    func testShortLinkExpansionAndOfflineErrorPropagation() async {
        let expanded = URL(string: "https://www.google.com/maps/place/Quan+Com/@10.8712,106.7689,17z/data=!3d10.8712!4d106.7689")!
        let okResolver = StubRedirectResolver(resolvedURL: expanded)
        let okHandler = ShareLinkHandler(redirectResolver: okResolver)

        let okResult = await okHandler.handleSharedText("Chia sẻ vị trí: https://maps.app.goo.gl/xyz999")
        XCTAssertEqual(okResolver.callCount, 1)
        if case .failure(let err) = okResult {
            XCTFail("Unexpected failure: \(err)")
        }

        let offlineResolver = StubRedirectResolver(error: URLError(.notConnectedToInternet))
        let offlineHandler = ShareLinkHandler(redirectResolver: offlineResolver)
        let offlineRes = await offlineHandler.handleSharedText("https://maps.app.goo.gl/xyz999")
        if case .failure(let err) = offlineRes {
            XCTAssertEqual(err.code, NaviErrorCode.netTimeout.rawValue)
        } else {
            XCTFail("Expected localized NET_TIMEOUT when offline short-link expansion fails")
        }
    }

    func testShareExtensionItemExtractorReadsPlainTextProvider() async {
        let provider = NSItemProvider(object: "https://maps.apple.com/?ll=10.7769,106.7009" as NSString)
        let extracted = await ShareExtensionItemExtractor.extractSharedText(from: [provider])
        XCTAssertEqual(extracted, "https://maps.apple.com/?ll=10.7769,106.7009")
    }

    @MainActor
    func testClipboardBannerDeduplicatesBothMapAndNonMapEntries() async {
        let clipboard = MockClipboardReader(changeCount: 5, stringValue: "Tin nhắn bình thường")
        let vm = ClipboardBannerViewModel(clipboard: clipboard, handler: ShareLinkHandler())

        vm.checkClipboardOnForeground()
        vm.checkClipboardOnForeground()
        XCTAssertNil(vm.detectedUrl)
        XCTAssertEqual(clipboard.stringReadCount, 1, "Must not re-read unchanged non-map clipboard")

        clipboard.update(changeCount: 7, value: "Địa chỉ: https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689")
        vm.checkClipboardOnForeground()
        XCTAssertEqual(vm.detectedUrl, "https://www.google.com/maps/dir/10.7769,106.7009/10.8712,106.7689")

        await vm.acceptDetectedClipboardLink()
        XCTAssertNil(vm.detectedUrl)
        XCTAssertNotNil(vm.lastOutcome)

        clipboard.update(changeCount: 8, value: "geo:10.7769,106.7009")
        vm.checkClipboardOnForeground()
        XCTAssertEqual(vm.detectedUrl, "geo:10.7769,106.7009")
        vm.dismissBanner()
        XCTAssertNil(vm.detectedUrl)
        vm.checkClipboardOnForeground()
        XCTAssertNil(vm.detectedUrl)
    }

    @MainActor
    func testClipboardBannerViewRendersAtDynamicType200Percent() {
        let banner = ClipboardBannerView(
            detectedUrl: "https://maps.app.goo.gl/AbCdEf12345",
            onNavigate: {},
            onDismiss: {}
        )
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
