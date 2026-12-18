import Foundation

public struct ApiGeoPoint: Codable, Equatable, Sendable {
    public let lat: Double
    public let lon: Double

    public init(lat: Double, lon: Double) {
        self.lat = lat
        self.lon = lon
    }
}

public struct ApiErrorPayload: Codable, Equatable, Sendable {
    public let errorCode: String
    public let upstreamCode: Int?
    public let retryable: Bool
    public let fallbackOffline: Bool
    public let retryAfterS: Int?

    enum CodingKeys: String, CodingKey {
        case errorCode = "error_code"
        case upstreamCode = "upstream_code"
        case retryable
        case fallbackOffline = "fallback_offline"
        case retryAfterS = "retry_after_s"
    }
}

public struct NaviApiError: Error, Equatable, Sendable {
    public let statusCode: Int
    public let payload: ApiErrorPayload?
    public let localized: LocalizedNaviError

    public var shouldFallbackOffline: Bool {
        payload?.fallbackOffline ?? localized.fallbackOffline
    }
}

public struct RouteApiRequest: Codable, Equatable, Sendable {
    public let origin: ApiGeoPoint
    public let destination: ApiGeoPoint
    public let viaPoints: [ApiGeoPoint]
    public let mode: String
    public let alternates: Int
    public let preferMainRoads: Bool
    public let headingDeg: Int?
    public let headingToleranceDeg: Int
    public let searchRadiusM: Int
    public let anti442Tier: Int

    enum CodingKeys: String, CodingKey {
        case origin, destination, mode, alternates
        case viaPoints = "via_points"
        case preferMainRoads = "prefer_main_roads"
        case headingDeg = "heading_deg"
        case headingToleranceDeg = "heading_tolerance_deg"
        case searchRadiusM = "search_radius_m"
        case anti442Tier = "anti_442_tier"
    }

    public init(
        origin: ApiGeoPoint,
        destination: ApiGeoPoint,
        viaPoints: [ApiGeoPoint] = [],
        mode: String = "motorcycle",
        alternates: Int = 2,
        preferMainRoads: Bool = false,
        headingDeg: Int? = nil,
        headingToleranceDeg: Int = 60,
        searchRadiusM: Int = 35,
        anti442Tier: Int = 1
    ) {
        self.origin = origin
        self.destination = destination
        self.viaPoints = viaPoints
        self.mode = mode
        self.alternates = alternates
        self.preferMainRoads = preferMainRoads
        self.headingDeg = headingDeg
        self.headingToleranceDeg = headingToleranceDeg
        self.searchRadiusM = searchRadiusM
        self.anti442Tier = anti442Tier
    }
}

public struct ApiRouteStep: Codable, Equatable, Sendable {
    public let maneuverId: UInt8
    public let roundaboutExit: UInt8
    public let distanceM: UInt32
    public let streetName: String
    public let location: ApiGeoPoint

    enum CodingKeys: String, CodingKey {
        case maneuverId = "maneuver_id"
        case roundaboutExit = "roundabout_exit"
        case distanceM = "distance_m"
        case streetName = "street_name"
        case location
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        maneuverId = try c.decode(UInt8.self, forKey: .maneuverId)
        roundaboutExit = try c.decodeIfPresent(UInt8.self, forKey: .roundaboutExit) ?? 0
        distanceM = try c.decode(UInt32.self, forKey: .distanceM)
        streetName = try c.decode(String.self, forKey: .streetName)
        location = try c.decode(ApiGeoPoint.self, forKey: .location)
    }
}

public struct ApiRouteItem: Codable, Equatable, Sendable {
    public let distanceM: UInt32
    public let durationS: UInt32
    public let polyline6: String
    public let steps: [ApiRouteStep]
    public let hasLastMileWalk: Bool
    public let lastMileWalkM: UInt16

    enum CodingKeys: String, CodingKey {
        case distanceM = "distance_m"
        case durationS = "duration_s"
        case polyline6, steps
        case hasLastMileWalk = "has_last_mile_walk"
        case lastMileWalkM = "last_mile_walk_m"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        distanceM = try c.decode(UInt32.self, forKey: .distanceM)
        durationS = try c.decode(UInt32.self, forKey: .durationS)
        polyline6 = try c.decode(String.self, forKey: .polyline6)
        steps = try c.decode([ApiRouteStep].self, forKey: .steps)
        hasLastMileWalk = try c.decodeIfPresent(Bool.self, forKey: .hasLastMileWalk) ?? false
        lastMileWalkM = try c.decodeIfPresent(UInt16.self, forKey: .lastMileWalkM) ?? 0
    }
}

public struct RouteApiResponse: Codable, Equatable, Sendable {
    public let routes: [ApiRouteItem]
}

public struct SearchPlaceItem: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let province34: String
    public let legacyProvince63: String?
    public let lat: Double
    public let lon: Double

    enum CodingKeys: String, CodingKey {
        case id, name, lat, lon
        case province34 = "province_34"
        case legacyProvince63 = "legacy_province_63"
    }

    public init(id: String, name: String, province34: String, legacyProvince63: String?, lat: Double, lon: Double) {
        self.id = id
        self.name = name
        self.province34 = province34
        self.legacyProvince63 = legacyProvince63
        self.lat = lat
        self.lon = lon
    }

    public var provinceDisplayVi: String {
        if let legacy = legacyProvince63, !legacy.isEmpty, legacy != province34 {
            return "\(province34) (\(legacy) cũ)"
        }
        return province34
    }
}

public struct SearchApiResponse: Codable, Equatable, Sendable {
    public let items: [SearchPlaceItem]
}
