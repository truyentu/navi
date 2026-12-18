import CryptoKit
import Foundation

public enum RpkTargetArchetype: String, CaseIterable, Equatable, Sendable {
    case capsule = "capsule"
    case bandPro = "band-pro"

    public var packageId: String {
        switch self {
        case .capsule: return "vn.navi.watch.capsule"
        case .bandPro: return "vn.navi.watch.bandpro"
        }
    }
}

public struct WatchDevicePreflight: Equatable, Sendable {
    public let batteryPct: Int
    public let freeStorageBytes: Int64

    public init(batteryPct: Int, freeStorageBytes: Int64) {
        self.batteryPct = batteryPct
        self.freeStorageBytes = freeStorageBytes
    }
}

public enum RpkOfflineInstallError: Error, Equatable, Sendable {
    case remoteDownloadForbidden
    case embeddedAssetMissing
    case checksumMismatch
    case watchBatteryLow(actualPct: Int, minimumPct: Int)
    case watchStorageLow(actualBytes: Int64, minimumBytes: Int64)
    case prepareTimeout
    case uninstallFailed
    case invalidPackageId
}

public struct RpkInstallReceipt: Equatable, Sendable {
    public let target: RpkTargetArchetype
    public let bytesTransferred: Int
    public let chunksSent: Int
    public let sha256Hex: String

    public init(target: RpkTargetArchetype, bytesTransferred: Int, chunksSent: Int, sha256Hex: String) {
        self.target = target
        self.bytesTransferred = bytesTransferred
        self.chunksSent = chunksSent
        self.sha256Hex = sha256Hex
    }
}

public struct RpkUninstallReceipt: Equatable, Sendable {
    public let packageId: String
    public let verified: Bool

    public init(packageId: String, verified: Bool) {
        self.packageId = packageId
        self.verified = verified
    }
}

public protocol RpkMassTransportProtocol: AnyObject {
    func sendMassPrepare(targetId: String, byteCount: Int, sha256Hex: String, nowMs: UInt64) throws -> Bool
    func sendMassChunk(_ chunk: Data, sequence: Int, nowMs: UInt64) throws
    func sendMassCommit(targetId: String, sha256Hex: String, nowMs: UInt64) throws -> Bool
    func sendMassUninstall(packageId: String, nowMs: UInt64) throws -> Bool
}

// Wave 1 framing placeholder over BLE V2 (replaced with verified Vela Mass-Data framing on Wave 2 bench)
public final class BleV2MassTransportAdapter: RpkMassTransportProtocol {
    public static let defaultWriteTimeoutMs: UInt64 = 5_000
    private let transport: BleV2Transport
    private let writeTimeoutMs: UInt64

    public init(transport: BleV2Transport, writeTimeoutMs: UInt64 = defaultWriteTimeoutMs) {
        self.transport = transport
        self.writeTimeoutMs = max(50, writeTimeoutMs)
    }

    public func sendMassPrepare(targetId: String, byteCount: Int, sha256Hex: String, nowMs: UInt64) throws -> Bool {
        let header = Data("MASS:PREP:\(targetId):\(byteCount):\(sha256Hex)".utf8)
        _ = try transport.sendRawMassPayload(header, nowMs: nowMs, waitTimeoutMs: writeTimeoutMs)
        return true
    }

    public func sendMassChunk(_ chunk: Data, sequence: Int, nowMs: UInt64) throws {
        var frame = Data([0x4D, UInt8(sequence & 0xFF), UInt8((sequence >> 8) & 0xFF)])
        frame.append(chunk)
        _ = try transport.sendRawMassPayload(frame, nowMs: nowMs, waitTimeoutMs: writeTimeoutMs)
    }

    public func sendMassCommit(targetId: String, sha256Hex: String, nowMs: UInt64) throws -> Bool {
        let commit = Data("MASS:COMMIT:\(targetId):\(sha256Hex)".utf8)
        _ = try transport.sendRawMassPayload(commit, nowMs: nowMs, waitTimeoutMs: writeTimeoutMs)
        return true
    }

    public func sendMassUninstall(packageId: String, nowMs: UInt64) throws -> Bool {
        let cmd = Data("MASS:UNINSTALL:\(packageId)".utf8)
        _ = try transport.sendRawMassPayload(cmd, nowMs: nowMs, waitTimeoutMs: writeTimeoutMs)
        return true
    }
}

public final class RpkOfflineInstaller {
    public static let minBatteryPct = 15
    public static let minFreeStorageBytes: Int64 = 5 * 1024 * 1024
    public static let massChunkBytes = 240

    // Wave 1 embedded offline fixture digests (swapped with signed watch artifacts in Wave 2)
    public static let pinnedSha256ByTarget: [RpkTargetArchetype: String] = [
        .capsule: "13193ae2fc3f867511871f415a79ca30ef33631a4f6c5e07d90c3b384ce604bb",
        .bandPro: "dc0120742c431c3b49494023f9189102ad35db497d6335e0f3ce563f9d9d17e9"
    ]

    private static let zipArchiveMagic = Data([0x50, 0x4B, 0x03, 0x04])
    private static let maxMassSequence = 0xFFFF
    private static let hexDigestChars = CharacterSet(charactersIn: "0123456789abcdefABCDEF")
    private static let packageIdChars = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-")

    private let bundle: Bundle

    public init(bundle: Bundle? = nil) {
        self.bundle = bundle ?? .module
    }

    // Apple App Store 2.5.2 compliance: strictly forbid remote downloads, remote file hosts & path traversal
    public func validateOfflineOnlyURL(_ url: URL) throws {
        guard url.isFileURL, url.scheme?.lowercased() == "file" else {
            throw RpkOfflineInstallError.remoteDownloadForbidden
        }
        if let host = url.host, !host.isEmpty, host.lowercased() != "localhost" {
            throw RpkOfflineInstallError.remoteDownloadForbidden
        }
        let decodedPath = url.path.removingPercentEncoding ?? url.path
        let decodedComponents = decodedPath.split(separator: "/").map(String.init)
        guard !url.pathComponents.contains(".."),
              !decodedComponents.contains(".."),
              !url.absoluteString.contains(".."),
              !url.absoluteString.lowercased().contains("%2e%2e") else {
            throw RpkOfflineInstallError.remoteDownloadForbidden
        }
    }

    public func validatePreflight(_ preflight: WatchDevicePreflight, requiredPayloadBytes: Int64 = 0) throws {
        guard preflight.batteryPct >= Self.minBatteryPct else {
            throw RpkOfflineInstallError.watchBatteryLow(
                actualPct: preflight.batteryPct,
                minimumPct: Self.minBatteryPct
            )
        }
        let required = max(Self.minFreeStorageBytes, requiredPayloadBytes)
        guard preflight.freeStorageBytes >= required else {
            throw RpkOfflineInstallError.watchStorageLow(
                actualBytes: preflight.freeStorageBytes,
                minimumBytes: required
            )
        }
    }

    public func loadEmbeddedRpkData(for target: RpkTargetArchetype) throws -> (data: Data, sha256Hex: String) {
        guard let url = bundle.url(forResource: target.rawValue, withExtension: "rpk"),
              let expected = Self.pinnedSha256ByTarget[target] else {
            throw RpkOfflineInstallError.embeddedAssetMissing
        }
        try validateOfflineOnlyURL(url)
        let bundleRoot = bundle.bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        let prefix = bundleRoot.hasSuffix("/") ? bundleRoot : bundleRoot + "/"
        guard url.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(prefix) else {
            throw RpkOfflineInstallError.remoteDownloadForbidden
        }
        return try loadAndVerifyLocalFile(at: url, expectedSha256: expected)
    }

    // Internal-only for unit verification; public API restricts installs to embedded bundle assets (Apple 2.5.2)
    internal func installFromURL(
        _ url: URL, target: RpkTargetArchetype, expectedSha256: String,
        preflight: WatchDevicePreflight, transport: RpkMassTransportProtocol,
        nowMs: UInt64, onProgress: ((Double) -> Void)? = nil
    ) throws -> RpkInstallReceipt {
        try validateOfflineOnlyURL(url)
        try validatePreflight(preflight)
        let (data, digest) = try loadAndVerifyLocalFile(at: url, expectedSha256: expectedSha256)
        try validatePreflight(preflight, requiredPayloadBytes: Int64(data.count))
        return try streamMassInstall(
            data: data, sha256Hex: digest, target: target,
            transport: transport, nowMs: nowMs, onProgress: onProgress
        )
    }

    public func installEmbedded(
        target: RpkTargetArchetype,
        preflight: WatchDevicePreflight,
        transport: RpkMassTransportProtocol,
        nowMs: UInt64,
        onProgress: ((Double) -> Void)? = nil
    ) throws -> RpkInstallReceipt {
        try validatePreflight(preflight)
        let (data, digest) = try loadEmbeddedRpkData(for: target)
        try validatePreflight(preflight, requiredPayloadBytes: Int64(data.count))
        return try streamMassInstall(
            data: data,
            sha256Hex: digest,
            target: target,
            transport: transport,
            nowMs: nowMs,
            onProgress: onProgress
        )
    }

    public func uninstall(
        packageId: String,
        transport: RpkMassTransportProtocol,
        nowMs: UInt64
    ) throws -> RpkUninstallReceipt {
        let trimmed = packageId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains(".."),
              trimmed.unicodeScalars.allSatisfy({ Self.packageIdChars.contains($0) }) else {
            throw RpkOfflineInstallError.invalidPackageId
        }
        let ok = try transport.sendMassUninstall(packageId: trimmed, nowMs: nowMs)
        guard ok else { throw RpkOfflineInstallError.uninstallFailed }
        return RpkUninstallReceipt(packageId: trimmed, verified: true)
    }

    private func loadAndVerifyLocalFile(at url: URL, expectedSha256: String) throws -> (Data, String) {
        guard expectedSha256.count == 64,
              expectedSha256.unicodeScalars.allSatisfy({ Self.hexDigestChars.contains($0) }) else {
            throw RpkOfflineInstallError.checksumMismatch
        }
        guard let data = try? Data(contentsOf: url), !data.isEmpty else {
            throw RpkOfflineInstallError.embeddedAssetMissing
        }
        let digest = Self.sha256Hex(of: data)
        guard digest == expectedSha256.lowercased() else {
            throw RpkOfflineInstallError.checksumMismatch
        }
        guard data.count >= Self.zipArchiveMagic.count,
              data.prefix(Self.zipArchiveMagic.count) == Self.zipArchiveMagic else {
            throw RpkOfflineInstallError.checksumMismatch
        }
        return (data, digest)
    }

    private func streamMassInstall(
        data: Data,
        sha256Hex: String,
        target: RpkTargetArchetype,
        transport: RpkMassTransportProtocol,
        nowMs: UInt64,
        onProgress: ((Double) -> Void)?
    ) throws -> RpkInstallReceipt {
        let totalChunks = (data.count + Self.massChunkBytes - 1) / Self.massChunkBytes
        guard totalChunks <= Self.maxMassSequence else {
            throw RpkOfflineInstallError.checksumMismatch
        }
        let ready = try transport.sendMassPrepare(
            targetId: target.packageId,
            byteCount: data.count,
            sha256Hex: sha256Hex,
            nowMs: nowMs
        )
        guard ready else { throw RpkOfflineInstallError.prepareTimeout }

        var offset = 0
        var seq = 0
        while offset < data.count {
            let end = min(data.count, offset + Self.massChunkBytes)
            let chunkTs = Self.saturatingAdd(nowMs, UInt64(seq) &* 20)
            try transport.sendMassChunk(data.subdata(in: offset..<end), sequence: seq, nowMs: chunkTs)
            offset = end
            seq += 1
            onProgress?(Double(offset) / Double(data.count))
        }

        let commitTs = Self.saturatingAdd(nowMs, (UInt64(seq) &* 20) &+ 50)
        let committed = try transport.sendMassCommit(
            targetId: target.packageId,
            sha256Hex: sha256Hex,
            nowMs: commitTs
        )
        guard committed else { throw RpkOfflineInstallError.prepareTimeout }
        return RpkInstallReceipt(target: target, bytesTransferred: data.count, chunksSent: seq, sha256Hex: sha256Hex)
    }

    private static func saturatingAdd(_ a: UInt64, _ b: UInt64) -> UInt64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        return overflow ? UInt64.max : sum
    }

    public static func sha256Hex(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
