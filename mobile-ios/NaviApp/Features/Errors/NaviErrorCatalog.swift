import Foundation
import NaviCoreStub

public enum NaviErrorSeverity: String, Codable, Equatable, Sendable {
    case info
    case warning
    case error
    case critical
}

public enum NaviErrorCategory: String, Codable, Equatable, Sendable {
    case routing
    case network
    case search
    case ble
    case watch
    case billing
    case auth
    case offline
    case gnss
}

public enum NaviErrorCode: String, CaseIterable, Codable, Equatable, Sendable {
    case routeNoPath = "ROUTE_NO_PATH"
    case routeOfflineFallback = "ROUTE_OFFLINE_FALLBACK"
    case netServerError = "NET_SERVER_ERROR"
    case netRateLimited = "NET_RATE_LIMITED"
    case netTimeout = "NET_TIMEOUT"
    case netTlsOrHttpError = "NET_TLS_OR_HTTP_ERROR"
    case searchRateLimited = "SEARCH_RATE_LIMITED"
    case searchOfflineFallback = "SEARCH_OFFLINE_FALLBACK"
    case bleInstallPrepareTimeout = "BLE_INSTALL_PREPARE_TIMEOUT"
    case bleAuthKeyRejected = "BLE_AUTH_KEY_REJECTED"
    case bleAuthKeyMasked = "BLE_AUTH_KEY_MASKED"
    case bleSessionHeldByCompanion = "BLE_SESSION_HELD_BY_COMPANION"
    case bleQueueFull = "BLE_QUEUE_FULL"
    case bleLinkLost = "BLE_LINK_LOST"
    case invalidBleInput = "INVALID_BLE_INPUT"
    case invalidUwpFrame = "INVALID_UWP_FRAME"
    case invalidDeviceProfile = "INVALID_DEVICE_PROFILE"
    case watchAppOutdated = "WATCH_APP_OUTDATED"
    case watchStorageLow = "WATCH_STORAGE_LOW"
    case watchBatteryLow = "WATCH_BATTERY_LOW"
    case watchMapRenderError = "WATCH_MAP_RENDER_ERROR"
    case watchUninstallFailed = "WATCH_UNINSTALL_FAILED"
    case huaweiWeError = "HUAWEI_WE_ERROR"
    case huaweiUpdatingStuck = "HUAWEI_UPDATING_STUCK"
    case oemAssociatedLaunchDenied = "OEM_ASSOCIATED_LAUNCH_DENIED"
    case billingIapRestricted = "BILLING_IAP_RESTRICTED"
    case billingPlayPriceTimeout = "BILLING_PLAY_PRICE_TIMEOUT"
    case billingNonGmsDevice = "BILLING_NON_GMS_DEVICE"
    case authSessionExpired = "AUTH_SESSION_EXPIRED"
    case offlinePackCorrupt = "OFFLINE_PACK_CORRUPT"
    case gnssSignalWeak = "GNSS_SIGNAL_WEAK"
}

public struct LocalizedNaviError: Error, Equatable, Identifiable, Codable, Sendable {
    public var id: String { code }
    public let code: String
    public let category: NaviErrorCategory
    public let severity: NaviErrorSeverity
    public let fallbackOffline: Bool
    public let retryable: Bool
    public let titleVi: String
    public let messageVi: String
    public let actionVi: String
    public let ctaVi: String

    enum CodingKeys: String, CodingKey {
        case code, category, severity, retryable
        case fallbackOffline = "fallback_offline"
        case titleVi = "title_vi"
        case messageVi = "message_vi"
        case actionVi = "action_vi"
        case ctaVi = "cta_vi"
    }
}

private struct ErrorCatalogEnvelope: Decodable {
    let schemaVersion: String
    let locale: String
    let errors: [LocalizedNaviError]

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case locale
        case errors
    }
}

public struct NaviErrorCatalog: Sendable {
    public static let shared: NaviErrorCatalog = {
        guard let url = Bundle.module.url(forResource: "error_catalog", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let loaded = try? NaviErrorCatalog(data: data) else {
            return NaviErrorCatalog(fallbackOnly: true)
        }
        return loaded
    }()

    public let schemaVersion: String
    public let locale: String
    private let entries: [String: LocalizedNaviError]

    public var count: Int { entries.count }

    public init(data: Data) throws {
        let env = try JSONDecoder().decode(ErrorCatalogEnvelope.self, from: data)
        self.schemaVersion = env.schemaVersion
        self.locale = env.locale
        self.entries = Dictionary(env.errors.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private init(fallbackOnly: Bool) {
        self.schemaVersion = "0.0.0"
        self.locale = "vi-VN"
        self.entries = [:]
    }

    private static let safeDefault = LocalizedNaviError(
        code: NaviErrorCode.netTlsOrHttpError.rawValue,
        category: .network,
        severity: .warning,
        fallbackOffline: true,
        retryable: true,
        titleVi: "Không thể kết nối máy chủ",
        messageVi: "Đường truyền mạng gặp sự cố tạm thời khi tải dữ liệu trực tuyến.",
        actionVi: "Kiểm tra kết nối mạng rồi bấm thử lại hoặc dùng chế độ ngoại tuyến.",
        ctaVi: "Thử lại"
    )

    public func resolve(_ code: NaviErrorCode) -> LocalizedNaviError {
        entries[code.rawValue] ?? entries[NaviErrorCode.netTlsOrHttpError.rawValue] ?? Self.safeDefault
    }

    public func resolve(rawCode: String) -> LocalizedNaviError {
        if let known = NaviErrorCode(rawValue: rawCode), let item = entries[known.rawValue] {
            return item
        }
        return resolve(.netTlsOrHttpError)
    }

    public func resolve(coreError: NaviError) -> LocalizedNaviError {
        switch coreError {
        case .routeNoPath: return resolve(.routeNoPath)
        case .netServerError: return resolve(.netServerError)
        case .netRateLimited: return resolve(.netRateLimited)
        case .netTimeout: return resolve(.netTimeout)
        case .netTlsOrHttpError: return resolve(.netTlsOrHttpError)
        case .bleAuthKeyRejected: return resolve(.bleAuthKeyRejected)
        case .bleAuthKeyMasked: return resolve(.bleAuthKeyMasked)
        case .bleSessionHeldByCompanion: return resolve(.bleSessionHeldByCompanion)
        case .bleQueueFull: return resolve(.bleQueueFull)
        case .bleInstallPrepareTimeout: return resolve(.bleInstallPrepareTimeout)
        case .watchAppOutdated: return resolve(.watchAppOutdated)
        case .watchMapRenderError: return resolve(.watchMapRenderError)
        case .invalidUwpFrame: return resolve(.invalidUwpFrame)
        case .invalidDeviceProfile: return resolve(.invalidDeviceProfile)
        case .invalidBleInput: return resolve(.invalidBleInput)
        case .offlinePackCorrupt: return resolve(.offlinePackCorrupt)
        case .authSessionExpired: return resolve(.authSessionExpired)
        }
    }

    public func resolve(urlError: URLError) -> LocalizedNaviError {
        switch urlError.code {
        case .timedOut, .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
            return resolve(.netTimeout)
        default:
            return resolve(.netTlsOrHttpError)
        }
    }

    public func resolve(httpStatus: Int, apiErrorCode: String?, isSearch: Bool = false) -> LocalizedNaviError {
        if let raw = apiErrorCode, let known = NaviErrorCode(rawValue: raw) {
            return resolve(known)
        }
        switch httpStatus {
        case 400: return resolve(isSearch ? .searchOfflineFallback : .routeNoPath)
        case 401: return resolve(.authSessionExpired)
        case 429: return resolve(isSearch ? .searchRateLimited : .netRateLimited)
        case 500...599: return resolve(.netServerError)
        default: return resolve(.netTlsOrHttpError)
        }
    }

    public func resolve(error: Error, isSearch: Bool = false) -> LocalizedNaviError {
        if let localized = error as? LocalizedNaviError { return localized }
        if let apiErr = error as? NaviApiError { return apiErr.localized }
        if let coreErr = error as? NaviError { return resolve(coreError: coreErr) }
        if let urlErr = error as? URLError {
            return isSearch ? resolve(.searchOfflineFallback) : resolve(urlError: urlErr)
        }
        return resolve(isSearch ? .searchOfflineFallback : .netTlsOrHttpError)
    }
}
