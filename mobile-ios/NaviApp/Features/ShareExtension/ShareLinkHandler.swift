import Combine
import Foundation
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif
import NaviCoreStub

public protocol ShareRedirectResolving {
    func resolveShortLink(_ url: URL, maxHops: Int) async throws -> URL
}

private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

public final class NoRedirectSessionResolver: ShareRedirectResolving {
    private static let hopHosts: Set<String> = ["maps.app.goo.gl", "goo.gl", "consent.google.com"]

    public init() {}

    public func resolveShortLink(_ url: URL, maxHops: Int = 5) async throws -> URL {
        let delegate = NoRedirectDelegate()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var current = url
        for _ in 0..<max(1, maxHops) {
            guard let host = current.host?.lowercased(), Self.hopHosts.contains(host) else { break }
            var req = URLRequest(url: current, timeoutInterval: 5.0)
            req.httpMethod = "GET"
            if host == "consent.google.com" {
                req.setValue("CONSENT=YES+", forHTTPHeaderField: "Cookie")
            }
            let (_, response) = try await session.data(for: req)
            guard let http = response as? HTTPURLResponse,
                  (300...399).contains(http.statusCode),
                  let location = http.value(forHTTPHeaderField: "Location"),
                  let next = URL(string: location, relativeTo: current)?.absoluteURL,
                  let nextScheme = next.scheme?.lowercased(),
                  (nextScheme == "https" || nextScheme == "http") else {
                break
            }
            current = next
        }
        return current
    }
}

public enum ShareParseOutcome: Equatable {
    case singleDestination(GeoPoint, sourceUrl: String)
    case multiWaypointRoute(origin: GeoPoint, viaPoints: [GeoPoint], destination: GeoPoint, sourceUrl: String)
    case placeSearchFallback(query: String, sourceUrl: String)
}

public enum ShareExtensionItemExtractor {
    public static func extractSharedText(from providers: [NSItemProvider]) async -> String? {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let url = await loadObject(from: provider, typeId: UTType.url.identifier) as? URL {
                return url.absoluteString
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let item = await loadObject(from: provider, typeId: UTType.plainText.identifier) {
                if let text = item as? String { return text }
                if let data = item as? Data, let text = String(data: data, encoding: .utf8) { return text }
            }
        }
        return nil
    }

    private static func loadObject(from provider: NSItemProvider, typeId: String) async -> NSSecureCoding? {
        await withCheckedContinuation { continuation in
            provider.loadItem(forTypeIdentifier: typeId, options: nil) { item, _ in
                continuation.resume(returning: item)
            }
        }
    }
}

public struct ShareLinkHandler {
    private static let shortHosts: Set<String> = ["maps.app.goo.gl", "goo.gl"]
    private static let directMapHosts: Set<String> = [
        "maps.app.goo.gl", "goo.gl", "maps.apple.com", "maps.google.com", "maps.google.com.vn",
    ]
    private static let googleWebHosts: Set<String> = [
        "google.com", "www.google.com", "google.com.vn", "www.google.com.vn",
    ]
    private static let trimChars = CharacterSet(charactersIn: ".,!?;:()[]{}\"'<>")

    public let catalog: NaviErrorCatalog
    public let redirectResolver: ShareRedirectResolving
    private let parseShareLinkFn: (String) throws -> [GeoPoint]

    public init(
        catalog: NaviErrorCatalog = .shared,
        redirectResolver: ShareRedirectResolving = NoRedirectSessionResolver(),
        parseShareLinkFn: @escaping (String) throws -> [GeoPoint] = parseShareLink(rawUrl:)
    ) {
        self.catalog = catalog
        self.redirectResolver = redirectResolver
        self.parseShareLinkFn = parseShareLinkFn
    }

    public func extractSupportedUrl(from rawText: String) -> String? {
        for rawToken in rawText.split(whereSeparator: \.isWhitespace) {
            let token = String(rawToken).trimmingCharacters(in: Self.trimChars)
            if token.lowercased().hasPrefix("geo:") {
                return "geo:" + token.dropFirst(4)
            }
            guard let url = URL(string: token),
                  let scheme = url.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  let host = url.host?.lowercased(),
                  isSupportedMapHost(host, path: url.path.lowercased()) else {
                continue
            }
            return token
        }
        return nil
    }

    public func handleSharedText(_ rawText: String) async -> Result<ShareParseOutcome, LocalizedNaviError> {
        guard let extracted = extractSupportedUrl(from: rawText) else {
            return .failure(catalog.resolve(.routeNoPath))
        }

        var targetUrl = extracted
        if let parsed = URL(string: extracted),
           let host = parsed.host?.lowercased(),
           Self.shortHosts.contains(host) {
            do {
                let expanded = try await redirectResolver.resolveShortLink(parsed, maxHops: 5)
                targetUrl = expanded.absoluteString
            } catch let urlErr as URLError {
                return .failure(catalog.resolve(urlError: urlErr))
            } catch {
                return .failure(catalog.resolve(error: error))
            }
        }

        do {
            let points = try parseShareLinkFn(targetUrl)
            if points.count == 1 {
                return .success(.singleDestination(points[0], sourceUrl: targetUrl))
            }
            if points.count >= 2 {
                let via = points.count > 2 ? Array(points[1..<(points.count - 1)]) : []
                return .success(.multiWaypointRoute(origin: points[0], viaPoints: via, destination: points[points.count - 1], sourceUrl: targetUrl))
            }
        } catch let coreErr as NaviError {
            if let placeName = extractPlaceNameFallback(from: targetUrl) {
                return .success(.placeSearchFallback(query: placeName, sourceUrl: targetUrl))
            }
            return .failure(catalog.resolve(coreError: coreErr))
        } catch {
            return .failure(catalog.resolve(error: error))
        }
        return .failure(catalog.resolve(.routeNoPath))
    }

    private func isSupportedMapHost(_ host: String, path: String) -> Bool {
        if Self.directMapHosts.contains(host) { return true }
        return Self.googleWebHosts.contains(host) && path.contains("/maps")
    }

    private func extractPlaceNameFallback(from urlString: String) -> String? {
        guard let range = urlString.range(of: "/maps/place/") else { return nil }
        let tail = urlString[range.upperBound...]
        let rawSegment = tail.split(separator: "/").first.map(String.init) ?? ""
        let decoded = rawSegment.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? rawSegment
        let cleaned = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }
}

public protocol ClipboardReading {
    var changeCount: Int { get }
    var hasProbableURL: Bool { get }
    var stringValue: String? { get }
}

public final class SystemClipboardReader: ClipboardReading {
    public init() {}

    public var changeCount: Int {
        #if canImport(UIKit)
        UIPasteboard.general.changeCount
        #else
        0
        #endif
    }

    public var hasProbableURL: Bool {
        #if canImport(UIKit)
        UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings
        #else
        false
        #endif
    }

    public var stringValue: String? {
        #if canImport(UIKit)
        UIPasteboard.general.string
        #else
        nil
        #endif
    }
}

@MainActor
public final class ClipboardBannerViewModel: ObservableObject {
    @Published public private(set) var detectedUrl: String?
    @Published public private(set) var lastOutcome: ShareParseOutcome?
    @Published public private(set) var bannerError: LocalizedNaviError?

    private let clipboard: ClipboardReading
    private let handler: ShareLinkHandler
    private var lastHandledChangeCount: Int?

    public init(clipboard: ClipboardReading = SystemClipboardReader(), handler: ShareLinkHandler = ShareLinkHandler()) {
        self.clipboard = clipboard
        self.handler = handler
    }

    public func checkClipboardOnForeground() {
        let count = clipboard.changeCount
        guard count != lastHandledChangeCount else { return }
        guard clipboard.hasProbableURL,
              let raw = clipboard.stringValue,
              let url = handler.extractSupportedUrl(from: raw) else {
            lastHandledChangeCount = count
            detectedUrl = nil
            return
        }
        detectedUrl = url
    }

    public func acceptDetectedClipboardLink() async {
        guard let url = detectedUrl else { return }
        lastHandledChangeCount = clipboard.changeCount
        detectedUrl = nil
        await parseManualInput(url)
    }

    public func parseManualInput(_ rawText: String) async {
        switch await handler.handleSharedText(rawText) {
        case .success(let outcome):
            lastOutcome = outcome
            bannerError = nil
        case .failure(let err):
            lastOutcome = nil
            bannerError = err
        }
    }

    public func dismissBanner() {
        lastHandledChangeCount = clipboard.changeCount
        detectedUrl = nil
    }
}
