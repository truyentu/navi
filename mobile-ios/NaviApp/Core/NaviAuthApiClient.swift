import Foundation

public struct TrialApiRequest: Codable, Equatable, Sendable {
    public let deviceId: String
    public let accountId: String?
    public let platform: String

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case accountId = "account_id"
        case platform
    }

    public init(deviceId: String, accountId: String? = nil, platform: String = "ios") {
        self.deviceId = deviceId
        self.accountId = accountId
        self.platform = platform
    }
}

public struct RefreshTokenRequest: Codable, Equatable, Sendable {
    public let refreshToken: String

    enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }

    public init(refreshToken: String) {
        self.refreshToken = refreshToken
    }
}

public struct AuthTokenResponse: Codable, Equatable, Sendable {
    public let accessToken: String
    public let refreshToken: String
    public let trialExpiresAt: String?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case trialExpiresAt = "trial_expires_at"
    }

    public init(accessToken: String, refreshToken: String, trialExpiresAt: String? = nil) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
        self.trialExpiresAt = trialExpiresAt
    }
}

public enum EntitlementTier: String, Codable, Equatable, Sendable {
    case free
    case trial
    case pro

    public var labelVi: String {
        switch self {
        case .free: return "Gói Miễn phí"
        case .trial: return "Đang dùng thử 7 ngày"
        case .pro: return "Navi Pro"
        }
    }
}

public struct EntitlementResponse: Codable, Equatable, Sendable {
    public let tier: EntitlementTier
    public let activeUntil: String?

    enum CodingKeys: String, CodingKey {
        case tier
        case activeUntil = "active_until"
    }

    public init(tier: EntitlementTier, activeUntil: String? = nil) {
        self.tier = tier
        self.activeUntil = activeUntil
    }
}

public protocol NaviAuthApiClientProtocol: Sendable {
    func startNonIapTrial(_ request: TrialApiRequest) async throws -> AuthTokenResponse
    func refreshSession(refreshToken: String) async throws -> AuthTokenResponse
    func getEntitlements(accessToken: String) async throws -> EntitlementResponse
}

public final class NaviAuthApiClient: NaviAuthApiClientProtocol {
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
        timeoutSeconds: TimeInterval = 8.0
    ) {
        self.baseURL = baseURL
        self.deviceToken = deviceToken
        self.session = session
        self.catalog = catalog
        self.timeoutSeconds = max(1.0, timeoutSeconds)
    }

    public func startNonIapTrial(_ request: TrialApiRequest) async throws -> AuthTokenResponse {
        var req = makeRequest(path: "v1/auth/trial", method: "POST", bearerToken: nil)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(request)
        return try await execute(req)
    }

    public func refreshSession(refreshToken: String) async throws -> AuthTokenResponse {
        var req = makeRequest(path: "v1/auth/refresh", method: "POST", bearerToken: nil)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(RefreshTokenRequest(refreshToken: refreshToken))
        return try await execute(req)
    }

    public func getEntitlements(accessToken: String) async throws -> EntitlementResponse {
        let req = makeRequest(path: "v1/entitlements", method: "GET", bearerToken: accessToken)
        return try await execute(req)
    }

    private func makeRequest(path: String, method: String, bearerToken: String?) -> URLRequest {
        var req = URLRequest(url: baseURL.appendingPathComponent(path), timeoutInterval: timeoutSeconds)
        req.httpMethod = method
        req.setValue(deviceToken, forHTTPHeaderField: "X-Device-Token")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearerToken, !bearerToken.isEmpty {
            req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func execute<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            throw CancellationError()
        } catch let urlErr as URLError {
            throw NaviApiError(statusCode: 0, payload: nil, localized: catalog.resolve(urlError: urlErr))
        } catch {
            throw NaviApiError(statusCode: 0, payload: nil, localized: catalog.resolve(error: error))
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200...299).contains(status) else {
            let payload = try? JSONDecoder().decode(ApiErrorPayload.self, from: data)
            let code = payload?.errorCode ?? (status == 400 ? NaviErrorCode.authSessionExpired.rawValue : nil)
            let localized = catalog.resolve(httpStatus: status, apiErrorCode: code, isSearch: false)
            throw NaviApiError(statusCode: status, payload: payload, localized: localized)
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw NaviApiError(statusCode: status, payload: nil, localized: catalog.resolve(.netTlsOrHttpError))
        }
    }
}
