import Foundation

public protocol NaviApiClientProtocol: Sendable {
    func computeRoute(_ request: RouteApiRequest, scenario: String?) async throws -> RouteApiResponse
    func searchPlaces(
        query: String,
        limit: Int,
        includeLegacy63: Bool,
        near: ApiGeoPoint?,
        scenario: String?
    ) async throws -> SearchApiResponse
}

public final class NaviApiClient: NaviApiClientProtocol {
    public static let defaultTimeoutSeconds: TimeInterval = 8.0
    public static let maxSearchQueryLength: Int = 160

    public let baseURL: URL
    public let deviceToken: String
    private let session: URLSession
    private let catalog: NaviErrorCatalog
    private let timeoutSeconds: TimeInterval

    public init(
        baseURL: URL = URL(string: "http://127.0.0.1:8089")!,
        deviceToken: String,
        session: URLSession = .shared,
        catalog: NaviErrorCatalog = .shared,
        timeoutSeconds: TimeInterval = NaviApiClient.defaultTimeoutSeconds
    ) {
        self.baseURL = baseURL
        self.deviceToken = deviceToken
        self.session = session
        self.catalog = catalog
        self.timeoutSeconds = max(1.0, timeoutSeconds)
    }

    public func computeRoute(_ request: RouteApiRequest, scenario: String? = nil) async throws -> RouteApiResponse {
        var req = makeRequest(path: "/v1/route", method: "POST", scenario: scenario)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(request)
        return try await execute(req, isSearch: false)
    }

    public func searchPlaces(
        query: String,
        limit: Int = 5,
        includeLegacy63: Bool = true,
        near: ApiGeoPoint? = nil,
        scenario: String? = nil
    ) async throws -> SearchApiResponse {
        let clampedQuery = String(query.prefix(Self.maxSearchQueryLength))
        var comps = URLComponents(url: baseURL.appendingPathComponent("v1/search"), resolvingAgainstBaseURL: false)
        var items = [
            URLQueryItem(name: "q", value: clampedQuery),
            URLQueryItem(name: "limit", value: String(min(20, max(1, limit)))),
            URLQueryItem(name: "include_legacy_63", value: includeLegacy63 ? "true" : "false"),
        ]
        if let near {
            items.append(URLQueryItem(name: "lat", value: String(near.lat)))
            items.append(URLQueryItem(name: "lon", value: String(near.lon)))
        }
        comps?.queryItems = items
        let url = comps?.url ?? baseURL.appendingPathComponent("v1/search")
        var req = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        req.httpMethod = "GET"
        applyHeaders(&req, scenario: scenario)
        return try await execute(req, isSearch: true)
    }

    private func makeRequest(path: String, method: String, scenario: String?) -> URLRequest {
        let trimmed = path.hasPrefix("/") ? String(path.dropFirst()) : path
        var req = URLRequest(url: baseURL.appendingPathComponent(trimmed), timeoutInterval: timeoutSeconds)
        req.httpMethod = method
        applyHeaders(&req, scenario: scenario)
        return req
    }

    private func applyHeaders(_ req: inout URLRequest, scenario: String?) {
        req.setValue(deviceToken, forHTTPHeaderField: "X-Device-Token")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let scenario, !scenario.isEmpty {
            req.setValue(scenario, forHTTPHeaderField: "X-Mock-Scenario")
        }
    }

    private func execute<T: Decodable>(_ request: URLRequest, isSearch: Bool) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            throw CancellationError()
        } catch let urlErr as URLError {
            let localized = isSearch ? catalog.resolve(.searchOfflineFallback) : catalog.resolve(urlError: urlErr)
            throw NaviApiError(statusCode: 0, payload: nil, localized: localized)
        } catch {
            let localized = catalog.resolve(error: error, isSearch: isSearch)
            throw NaviApiError(statusCode: 0, payload: nil, localized: localized)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let payload = try? JSONDecoder().decode(ApiErrorPayload.self, from: data)
            let localized = catalog.resolve(httpStatus: status, apiErrorCode: payload?.errorCode, isSearch: isSearch)
            throw NaviApiError(statusCode: status, payload: payload, localized: localized)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let localized = catalog.resolve(isSearch ? .searchOfflineFallback : .netTlsOrHttpError)
            throw NaviApiError(statusCode: status, payload: nil, localized: localized)
        }
    }
}
