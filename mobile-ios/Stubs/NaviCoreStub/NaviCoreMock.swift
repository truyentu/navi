// Deterministic Swift session stub matching frozen contracts/uniffi/navi_core.udl (M0-U4).
// Enables AG-3 (iOS SwiftUI) development on Day 1 without waiting for Rust XCFramework.

import Foundation

private func mockCrc8(_ bytes: [UInt8]) -> UInt8 {
    var crc: UInt8 = 0
    for byte in bytes {
        crc ^= byte
        for _ in 0..<8 { crc = (crc & 0x80) != 0 ? (crc &<< 1) ^ 0x07 : (crc &<< 1) }
    }
    return crc
}

private func truncateUtf8(_ text: String, maxBytes: Int) -> [UInt8] {
    let raw = [UInt8](text.utf8)
    guard raw.count > maxBytes else { return raw }
    var end = max(0, maxBytes)
    while end > 0 && (raw[end] & 0xC0) == 0x80 { end -= 1 }
    return Array(raw[0..<end])
}

public func encodeUwpFrame(frame: UwpFrame) throws -> Data {
    guard (1...6).contains(frame.msgType) else { throw NaviError.invalidUwpFrame }
    var body: [UInt8] = [0xA1, frame.msgType, frame.seq, frame.flags]
    body.append(contentsOf: frame.payload)
    body.append(mockCrc8(body))
    return Data(body)
}

public func decodeUwpFrame(raw: Data) throws -> UwpFrame {
    let b = [UInt8](raw)
    guard b.count >= 5, b[0] == 0xA1, (1...6).contains(b[1]),
          mockCrc8(Array(b.dropLast())) == b.last else { throw NaviError.invalidUwpFrame }
    return UwpFrame(msgType: b[1], seq: b[2], flags: b[3], payload: Data(b[4..<(b.count - 1)]))
}

public func parseShareLink(rawUrl: String) throws -> [GeoPoint] {
    guard rawUrl.contains("http") || rawUrl.hasPrefix("geo:") else { throw NaviError.routeNoPath }
    return [GeoPoint(lat: 10.7769, lon: 106.7009), GeoPoint(lat: 10.8712, lon: 106.7689)]
}

public func normalizeVnQuery(rawQuery: String) -> String {
    let folded = rawQuery.replacingOccurrences(of: "đ", with: "d").replacingOccurrences(of: "Đ", with: "D")
    return folded.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN")).trimmingCharacters(in: .whitespacesAndNewlines)
}

public final class NaviCoreSession {
    private var deviceToken: String
    private var state: TripState = .idle
    private var tripId: UInt16 = 0
    private var seq: UInt8 = 0
    private var lastSampleMs: UInt64 = 0
    private var lastEndMs: UInt64 = 0
    private var idlePendingYield = false
    private var watchDetached = false
    private var lastLat = 10.7769, lastLon = 106.7009
    private var txQueue: [TxPacket] = []
    private var pins: [PersonalPinInput] = []
    private var haptic = HapticSettings(preset: .full, masterEnabled: true, turnsEnabled: true, speedcamEnabled: true, overspeedEnabled: true, callsEnabled: true, strengthLevel: 2, cooldownS: 15)

    public init(config: SessionConfig) throws {
        guard config.deviceProfileJson.contains("model_id") else { throw NaviError.invalidDeviceProfile }
        self.deviceToken = config.deviceToken
    }

    public func setDeviceToken(deviceToken: String) { self.deviceToken = deviceToken }
    public func loadDeviceProfile(deviceProfileJson: String) throws { guard deviceProfileJson.contains("model_id") else { throw NaviError.invalidDeviceProfile } }
    public func mountOfflinePack(packPath: String) throws { guard !packPath.isEmpty else { throw NaviError.offlinePackCorrupt } }

    public func planRoute(req: RouteRequest) throws -> RoutePlanResult {
        let step = RouteStep(maneuverId: 3, roundaboutExit: 0, distanceM: 180, streetName: "189/11 Hoàng Cầm, Thủ Đức", location: req.destination)
        let reg = RegulationNotice(code: "P131B_ODD_EVEN", severity: 2, summaryVi: "Cấm đỗ xe ngày lẻ theo biển P.131b", activeNow: true)
        let c0 = RouteCandidate(index: 0, distanceM: 6400, durationS: 920, polyline6: "_p~iF~ps|U_ulLnnqC", steps: [step], hasLastMileWalk: false, lastMileWalkM: 0, usedOfflineEngine: false, regulations: [reg])
        return RoutePlanResult(candidates: [c0], servedOffline: false)
    }

    public func startTrip(routeIndex: UInt32) throws -> UInt16 {
        guard routeIndex <= 2 else { throw NaviError.routeNoPath }
        tripId = tripId &+ 1; if tripId == 0 { tripId = 1 }; state = .navigating; watchDetached = false; idlePendingYield = false
        return tripId
    }

    public func stopTrip() { state = .idle; lastEndMs = lastSampleMs; idlePendingYield = true; txQueue.removeAll() }
    public func startFreeRide() -> UInt16 { tripId = tripId &+ 1; if tripId == 0 { tripId = 1 }; state = .navigating; watchDetached = false; idlePendingYield = false; return tripId }
    public func setHapticSettings(settings: HapticSettings) { self.haptic = settings }
    public func addPersonalPin(pin: PersonalPinInput) { pins.append(pin) }

    public func getTripSnapshot() -> TripSnapshot {
        TripSnapshot(state: state, tripId: tripId, snappedLat: lastLat, snappedLon: lastLon, headingDeg: 90, speedKphX10: state == .navigating ? 360 : 0, speedLimitKph: 50, speedLimitVerified: true, camType: 2, camDistM: 240, zoneFlags: 0x41, maneuverId: 3, maneuverDistM: 180, etaMin: 12, totalRemHm: 48, streetName: "189/11 Hoàng Cầm, Thủ Đức", watchDetached: watchDetached)
    }

    public func pushSensorSample(sample: SensorSample) {
        lastLat = sample.lat; lastLon = sample.lon; lastSampleMs = sample.timestampMs
        guard state == .navigating else { return }
        seq = seq &+ 1
        let spd = UInt16(max(0, min(65535, Int(((sample.dopplerSpeedMps ?? 0) * 36.0).rounded()))))
        let st = truncateUtf8("189/11 Hoàng Cầm, Thủ Đức", maxBytes: 33)
        var p: [UInt8] = [UInt8(tripId & 0xFF), UInt8(tripId >> 8), 0xE8, 0x03, UInt8(spd & 0xFF), UInt8(spd >> 8), 50, 0, 0, 0, 3, 0, 180, 0, 0, 0, 12, 0, 48, 0, 90, 0, 0, 6, 0x41, UInt8(st.count)]
        p.append(contentsOf: st)
        if let wire = try? encodeUwpFrame(frame: UwpFrame(msgType: 0x02, seq: seq, flags: 0x81, payload: Data(p))) {
            txQueue.removeAll { $0.priority == .p1LatestTelemetry }
            txQueue.append(TxPacket(priority: .p1LatestTelemetry, seq: seq, wireBytes: wire))
        }
    }

    public func pushIncomingCall(call: CallAlertInput) {
        seq = seq &+ 1
        let flags: UInt8 = (call.isRinging ? 1 : 0) | (call.isEnded ? 2 : 0) | (call.isVideoCall ? 4 : 0)
        let name = truncateUtf8(call.callerName, maxBytes: 47)
        var p: [UInt8] = [UInt8(call.callId & 0xFF), UInt8(call.callId >> 8), call.appId, UInt8(name.count)]
        p.append(contentsOf: name)
        if let wire = try? encodeUwpFrame(frame: UwpFrame(msgType: 0x06, seq: seq, flags: flags, payload: Data(p))) {
            txQueue.insert(TxPacket(priority: .p0Critical, seq: seq, wireBytes: wire), at: 0)
        }
    }

    public func checkRouteRegulations(polyline6: String, epochSec: Int64) -> [RegulationNotice] {
        polyline6.isEmpty ? [] : [RegulationNotice(code: "P131B_ODD_EVEN", severity: 2, summaryVi: "Kiểm tra cục bộ quy định chẵn lẻ", activeNow: (epochSec % 2) == 0)]
    }

    public func handleWatchBytes(rawFrame: Data) throws -> WatchAction? {
        let f = try decodeUwpFrame(raw: rawFrame)
        guard f.msgType == 0x05 else { return nil }
        let p = [UInt8](f.payload)
        guard p.count == 9 else { throw NaviError.invalidUwpFrame }
        let tid = UInt16(p[0]) | (UInt16(p[1]) << 8), ev = p[2]
        if ev == 9 { watchDetached = true } else if ev == 10 { watchDetached = false }
        return WatchAction(tripId: tid, eventType: ev, param1: UInt16(p[3]) | (UInt16(p[4]) << 8), param2: UInt16(p[5]) | (UInt16(p[6]) << 8), watchBatPct: p[7], rssiNeg: p[8])
    }

    public func pollNextTxFrame(nowMs: UInt64) -> TxPacket? { (state == .idle && txQueue.isEmpty) ? nil : (txQueue.isEmpty ? nil : txQueue.removeFirst()) }
    public func ackTxFrame(seq: UInt8, nowMs: UInt64) { if state == .idle { lastEndMs = nowMs; idlePendingYield = true } }

    public func packVectorFrame(scaleCm: UInt16, polyline6: String) throws -> Data {
        guard scaleCm >= 1, !polyline6.isEmpty else { throw NaviError.invalidUwpFrame }
        seq = seq &+ 1
        return try encodeUwpFrame(frame: UwpFrame(msgType: 0x03, seq: seq, flags: 1, payload: Data([UInt8(scaleCm & 0xFF), UInt8(scaleCm >> 8), 0, 0, 0, 0, 1, 0, 0, 0, 20])))
    }

    public func packMicroBitmap(tripId: UInt16, bitmapId: UInt8, width: UInt8, height: UInt8, pngBytes: Data) throws -> [Data] {
        let raw = [UInt8](pngBytes)
        guard !raw.isEmpty, width >= 1, height >= 1 else { throw NaviError.invalidUwpFrame }
        let total = (raw.count + 679) / 680
        guard total <= 255 else { throw NaviError.invalidUwpFrame }
        return try (0..<total).map { idx in
            seq = seq &+ 1
            let start = idx * 680, end = min(raw.count, start + 680)
            var p: [UInt8] = [UInt8(tripId & 0xFF), UInt8(tripId >> 8), bitmapId, UInt8(idx), UInt8(total), width, height, 2]
            p.append(contentsOf: raw[start..<end])
            return try encodeUwpFrame(frame: UwpFrame(msgType: 0x04, seq: seq, flags: 0, payload: Data(p)))
        }
    }

    public func bleV2StartAuth(phoneNonce16: Data) throws -> Data {
        guard phoneNonce16.count == 16 else { throw NaviError.invalidBleInput }; return Data([0x01, 0x00]) + phoneNonce16
    }

    public func bleV2VerifyStep2Candidates(phoneNonce16: Data, watchNonce16: Data, watchHmac32: Data, candidateKeys: [Data]) throws -> BleV2Step2Verification {
        guard phoneNonce16.count == 16, watchNonce16.count == 16, watchHmac32.count == 32 else { throw NaviError.invalidBleInput }
        if candidateKeys.isEmpty { return BleV2Step2Verification(matched: false, matchedCandidateIdx: nil, sessionEncKey: nil, sessionDecKey: nil) }
        return BleV2Step2Verification(matched: true, matchedCandidateIdx: 0, sessionEncKey: Data(repeating: 0x11, count: 16), sessionDecKey: Data(repeating: 0x22, count: 16))
    }

    public func bleV2BuildStep3(leastPrivilegeCapability: UInt32, phoneName: String) throws -> Data {
        guard leastPrivilegeCapability != 0, ~leastPrivilegeCapability != 0, !phoneName.isEmpty else { throw NaviError.invalidBleInput }
        return Data([0x03, UInt8(leastPrivilegeCapability & 0xFF)] + truncateUtf8(phoneName, maxBytes: 16))
    }

    public func bleV2EncryptFrame(plaintext: Data) throws -> Data { guard !plaintext.isEmpty else { throw NaviError.invalidBleInput }; return plaintext }
    public func bleV2DecryptFrame(ciphertext: Data) throws -> Data { guard !ciphertext.isEmpty else { throw NaviError.invalidBleInput }; return ciphertext }

    public func bleV2ShouldYieldIdle(nowMs: UInt64) -> Bool {
        guard state == .idle, idlePendingYield else { return false }
        if lastEndMs == 0 { lastEndMs = nowMs; return false }
        return nowMs >= lastEndMs && (nowMs - lastEndMs) >= 30_000
    }
}
