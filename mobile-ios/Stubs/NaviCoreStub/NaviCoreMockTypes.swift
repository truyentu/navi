// Frozen UniFFI UDL types for Swift stub with explicit public initializers (M0-U4).

import Foundation

public enum NaviError: Error, Equatable {
    case routeNoPath, netServerError, netRateLimited, netTimeout, netTlsOrHttpError
    case bleAuthKeyRejected, bleAuthKeyMasked, bleSessionHeldByCompanion
    case bleQueueFull, bleInstallPrepareTimeout, watchAppOutdated, watchMapRenderError
    case invalidUwpFrame, invalidDeviceProfile, invalidBleInput
    case offlinePackCorrupt, authSessionExpired
}
public enum TravelMode: Equatable { case motorcycle, car, walk }
public enum TripState: Equatable { case idle, routing, navigating, arrived }
public enum TxPriority: Equatable { case p0Critical, p1LatestTelemetry, p2PreemptibleMap }
public enum HapticPreset: Equatable { case off, full, driverFocus, speedCamOnly }

public struct GeoPoint: Equatable {
    public let lat: Double; public let lon: Double
    public init(lat: Double, lon: Double) { self.lat = lat; self.lon = lon }
}
public struct UwpFrame: Equatable {
    public let msgType: UInt8; public let seq: UInt8; public let flags: UInt8; public let payload: Data
    public init(msgType: UInt8, seq: UInt8, flags: UInt8, payload: Data) { self.msgType = msgType; self.seq = seq; self.flags = flags; self.payload = payload }
}
public struct TxPacket: Equatable {
    public let priority: TxPriority; public let seq: UInt8; public let wireBytes: Data
    public init(priority: TxPriority, seq: UInt8, wireBytes: Data) { self.priority = priority; self.seq = seq; self.wireBytes = wireBytes }
}
public struct SessionConfig: Equatable {
    public let apiBaseUrl: String; public let deviceToken: String; public let deviceProfileJson: String
    public init(apiBaseUrl: String, deviceToken: String, deviceProfileJson: String) { self.apiBaseUrl = apiBaseUrl; self.deviceToken = deviceToken; self.deviceProfileJson = deviceProfileJson }
}
public struct WatchAction: Equatable {
    public let tripId: UInt16; public let eventType: UInt8; public let param1: UInt16; public let param2: UInt16; public let watchBatPct: UInt8; public let rssiNeg: UInt8
    public init(tripId: UInt16, eventType: UInt8, param1: UInt16, param2: UInt16, watchBatPct: UInt8, rssiNeg: UInt8) {
        self.tripId = tripId; self.eventType = eventType; self.param1 = param1; self.param2 = param2; self.watchBatPct = watchBatPct; self.rssiNeg = rssiNeg
    }
}
public struct RegulationNotice: Equatable {
    public let code: String; public let severity: UInt8; public let summaryVi: String; public let activeNow: Bool
    public init(code: String, severity: UInt8, summaryVi: String, activeNow: Bool) { self.code = code; self.severity = severity; self.summaryVi = summaryVi; self.activeNow = activeNow }
}
public struct RouteStep: Equatable {
    public let maneuverId: UInt8; public let roundaboutExit: UInt8; public let distanceM: UInt32; public let streetName: String; public let location: GeoPoint
    public init(maneuverId: UInt8, roundaboutExit: UInt8, distanceM: UInt32, streetName: String, location: GeoPoint) {
        self.maneuverId = maneuverId; self.roundaboutExit = roundaboutExit; self.distanceM = distanceM; self.streetName = streetName; self.location = location
    }
}
public struct RoutePlanResult: Equatable {
    public let candidates: [RouteCandidate]; public let servedOffline: Bool
    public init(candidates: [RouteCandidate], servedOffline: Bool) { self.candidates = candidates; self.servedOffline = servedOffline }
}
public struct PersonalPinInput: Equatable {
    public let lat: Double; public let lon: Double; public let camType: UInt8; public let speedLimitKph: UInt8?; public let headingDeg: UInt16?
    public init(lat: Double, lon: Double, camType: UInt8, speedLimitKph: UInt8?, headingDeg: UInt16?) {
        self.lat = lat; self.lon = lon; self.camType = camType; self.speedLimitKph = speedLimitKph; self.headingDeg = headingDeg
    }
}
public struct BleV2Step2Verification: Equatable {
    public let matched: Bool; public let matchedCandidateIdx: UInt32?; public let sessionEncKey: Data?; public let sessionDecKey: Data?
    public init(matched: Bool, matchedCandidateIdx: UInt32?, sessionEncKey: Data?, sessionDecKey: Data?) {
        self.matched = matched; self.matchedCandidateIdx = matchedCandidateIdx; self.sessionEncKey = sessionEncKey; self.sessionDecKey = sessionDecKey
    }
}
public struct RouteRequest: Equatable {
    public let origin: GeoPoint; public let destination: GeoPoint; public let viaPoints: [GeoPoint]
    public let mode: TravelMode; public let preferMainRoads: Bool; public let headingDeg: UInt16?; public let allowOfflineFallback: Bool
    public init(origin: GeoPoint, destination: GeoPoint, viaPoints: [GeoPoint], mode: TravelMode, preferMainRoads: Bool, headingDeg: UInt16?, allowOfflineFallback: Bool) {
        self.origin = origin; self.destination = destination; self.viaPoints = viaPoints; self.mode = mode
        self.preferMainRoads = preferMainRoads; self.headingDeg = headingDeg; self.allowOfflineFallback = allowOfflineFallback
    }
}
public struct RouteCandidate: Equatable {
    public let index: UInt32; public let distanceM: UInt32; public let durationS: UInt32; public let polyline6: String
    public let steps: [RouteStep]; public let hasLastMileWalk: Bool; public let lastMileWalkM: UInt16
    public let usedOfflineEngine: Bool; public let regulations: [RegulationNotice]
    public init(index: UInt32, distanceM: UInt32, durationS: UInt32, polyline6: String, steps: [RouteStep], hasLastMileWalk: Bool, lastMileWalkM: UInt16, usedOfflineEngine: Bool, regulations: [RegulationNotice]) {
        self.index = index; self.distanceM = distanceM; self.durationS = durationS; self.polyline6 = polyline6; self.steps = steps
        self.hasLastMileWalk = hasLastMileWalk; self.lastMileWalkM = lastMileWalkM; self.usedOfflineEngine = usedOfflineEngine; self.regulations = regulations
    }
}
public struct SensorSample: Equatable {
    public let timestampMs: UInt64; public let lat: Double; public let lon: Double; public let accuracyM: Float
    public let dopplerSpeedMps: Float?; public let bearingDeg: Float?; public let accelVar: Float?; public let gyroNorm: Float?; public let pressureHpa: Float?
    public init(timestampMs: UInt64, lat: Double, lon: Double, accuracyM: Float, dopplerSpeedMps: Float?, bearingDeg: Float?, accelVar: Float?, gyroNorm: Float?, pressureHpa: Float?) {
        self.timestampMs = timestampMs; self.lat = lat; self.lon = lon; self.accuracyM = accuracyM
        self.dopplerSpeedMps = dopplerSpeedMps; self.bearingDeg = bearingDeg; self.accelVar = accelVar; self.gyroNorm = gyroNorm; self.pressureHpa = pressureHpa
    }
}
public struct TripSnapshot: Equatable {
    public let state: TripState; public let tripId: UInt16; public let snappedLat: Double; public let snappedLon: Double
    public let headingDeg: UInt16; public let speedKphX10: UInt16; public let speedLimitKph: UInt8; public let speedLimitVerified: Bool
    public let camType: UInt8; public let camDistM: UInt16; public let zoneFlags: UInt8; public let maneuverId: UInt8
    public let maneuverDistM: UInt32; public let etaMin: UInt16; public let totalRemHm: UInt16; public let streetName: String; public let watchDetached: Bool
    public init(state: TripState, tripId: UInt16, snappedLat: Double, snappedLon: Double, headingDeg: UInt16, speedKphX10: UInt16, speedLimitKph: UInt8, speedLimitVerified: Bool, camType: UInt8, camDistM: UInt16, zoneFlags: UInt8, maneuverId: UInt8, maneuverDistM: UInt32, etaMin: UInt16, totalRemHm: UInt16, streetName: String, watchDetached: Bool) {
        self.state = state; self.tripId = tripId; self.snappedLat = snappedLat; self.snappedLon = snappedLon; self.headingDeg = headingDeg
        self.speedKphX10 = speedKphX10; self.speedLimitKph = speedLimitKph; self.speedLimitVerified = speedLimitVerified; self.camType = camType
        self.camDistM = camDistM; self.zoneFlags = zoneFlags; self.maneuverId = maneuverId; self.maneuverDistM = maneuverDistM
        self.etaMin = etaMin; self.totalRemHm = totalRemHm; self.streetName = streetName; self.watchDetached = watchDetached
    }
}
public struct CallAlertInput: Equatable {
    public let callId: UInt16; public let appId: UInt8; public let callerName: String
    public let isRinging: Bool; public let isEnded: Bool; public let isVideoCall: Bool
    public init(callId: UInt16, appId: UInt8, callerName: String, isRinging: Bool, isEnded: Bool, isVideoCall: Bool) {
        self.callId = callId; self.appId = appId; self.callerName = callerName; self.isRinging = isRinging; self.isEnded = isEnded; self.isVideoCall = isVideoCall
    }
}
public struct HapticSettings: Equatable {
    public let preset: HapticPreset; public let masterEnabled: Bool; public let turnsEnabled: Bool
    public let speedcamEnabled: Bool; public let overspeedEnabled: Bool; public let callsEnabled: Bool
    public let strengthLevel: UInt8; public let cooldownS: UInt8
    public init(preset: HapticPreset, masterEnabled: Bool, turnsEnabled: Bool, speedcamEnabled: Bool, overspeedEnabled: Bool, callsEnabled: Bool, strengthLevel: UInt8, cooldownS: UInt8) {
        self.preset = preset; self.masterEnabled = masterEnabled; self.turnsEnabled = turnsEnabled; self.speedcamEnabled = speedcamEnabled
        self.overspeedEnabled = overspeedEnabled; self.callsEnabled = callsEnabled; self.strengthLevel = strengthLevel; self.cooldownS = cooldownS
    }
}
