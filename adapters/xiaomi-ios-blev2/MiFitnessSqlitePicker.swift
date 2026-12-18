import Foundation
import SQLite3
#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
#endif

public enum MiFitnessSqliteError: Error, Equatable, Sendable {
    case missingManifestSqlite
    case missingWalCompanion
    case missingShmCompanion
    case invalidSqliteHeader
    case securityScopeDenied
    case copyFailed
    case sqliteOpenFailed
    case authKeyMasked
    case noCandidateKeysFound
}

public struct SynchronizedSqliteBundle: Equatable, Sendable {
    public let sandboxDirectory: URL
    public let manifestURL: URL
    public let walURL: URL
    public let shmURL: URL
    public let totalCopiedBytes: Int64

    public init(sandboxDirectory: URL, manifestURL: URL, walURL: URL, shmURL: URL, totalCopiedBytes: Int64) {
        self.sandboxDirectory = sandboxDirectory
        self.manifestURL = manifestURL
        self.walURL = walURL
        self.shmURL = shmURL
        self.totalCopiedBytes = totalCopiedBytes
    }
}

public final class MiFitnessSqlitePicker {
    private static let manifestFileName = "manifest.sqlite"
    private static let walFileName = "manifest.sqlite-wal"
    private static let shmFileName = "manifest.sqlite-shm"
    private static let sqliteMagic = Data("SQLite format 3\0".utf8)
    private static let hexKeyRegex = try! NSRegularExpression(pattern: "(?<![0-9A-Fa-f])[0-9A-Fa-f]{32}(?![0-9A-Fa-f])")

    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    #if canImport(UIKit)
    @MainActor
    public func makeFolderPicker(delegate: UIDocumentPickerDelegate?) -> UIDocumentPickerViewController {
        let controller = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        controller.allowsMultipleSelection = false
        controller.delegate = delegate
        return controller
    }
    #endif

    public func copySynchronizedBundle(
        from sourceDirectory: URL,
        to sandboxRoot: URL,
        requireSecurityScope: Bool = false
    ) throws -> SynchronizedSqliteBundle {
        let accessed = sourceDirectory.startAccessingSecurityScopedResource()
        if requireSecurityScope && !accessed {
            throw MiFitnessSqliteError.securityScopeDenied
        }
        defer {
            if accessed { sourceDirectory.stopAccessingSecurityScopedResource() }
        }

        let srcManifest = sourceDirectory.appendingPathComponent(Self.manifestFileName)
        let srcWal = sourceDirectory.appendingPathComponent(Self.walFileName)
        let srcShm = sourceDirectory.appendingPathComponent(Self.shmFileName)

        guard fileManager.fileExists(atPath: srcManifest.path) else {
            throw MiFitnessSqliteError.missingManifestSqlite
        }
        guard fileManager.fileExists(atPath: srcWal.path) else {
            throw MiFitnessSqliteError.missingWalCompanion
        }
        guard fileManager.fileExists(atPath: srcShm.path) else {
            throw MiFitnessSqliteError.missingShmCompanion
        }

        let destDir = sandboxRoot.appendingPathComponent("mi_sync_\(UUID().uuidString)", isDirectory: true)
        do {
            try fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)
        } catch {
            throw MiFitnessSqliteError.copyFailed
        }

        var coordinatorError: NSError?
        var innerError: Error?
        var copiedBytes: Int64 = 0
        let dstManifest = destDir.appendingPathComponent(Self.manifestFileName)
        let dstWal = destDir.appendingPathComponent(Self.walFileName)
        let dstShm = destDir.appendingPathComponent(Self.shmFileName)

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: sourceDirectory, options: [], error: &coordinatorError) { coordinatedDir in
            do {
                let pairs: [(URL, URL)] = [
                    (coordinatedDir.appendingPathComponent(Self.manifestFileName), dstManifest),
                    (coordinatedDir.appendingPathComponent(Self.walFileName), dstWal),
                    (coordinatedDir.appendingPathComponent(Self.shmFileName), dstShm)
                ]
                for (src, dst) in pairs {
                    let data = try Data(contentsOf: src)
                    try data.write(to: dst, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
                    copiedBytes += Int64(data.count)
                }
            } catch {
                innerError = error
            }
        }

        if coordinatorError != nil || innerError != nil {
            try? fileManager.removeItem(at: destDir)
            throw MiFitnessSqliteError.copyFailed
        }

        let header: Data? = {
            guard let fh = try? FileHandle(forReadingFrom: dstManifest) else { return nil }
            defer { try? fh.close() }
            return try? fh.read(upToCount: Self.sqliteMagic.count)
        }()
        guard header == Self.sqliteMagic else {
            try? fileManager.removeItem(at: destDir)
            throw MiFitnessSqliteError.invalidSqliteHeader
        }

        return SynchronizedSqliteBundle(
            sandboxDirectory: destDir,
            manifestURL: dstManifest,
            walURL: dstWal,
            shmURL: dstShm,
            totalCopiedBytes: copiedBytes
        )
    }

    public func extractCandidateAuthKeys(from bundle: SynchronizedSqliteBundle) throws -> [Data] {
        var db: OpaquePointer?
        // Open private sandbox copy read-write so SQLite replays WAL + SHM cleanly
        let flags = SQLITE_OPEN_READWRITE
        guard sqlite3_open_v2(bundle.manifestURL.path, &db, flags, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw MiFitnessSqliteError.sqliteOpenFailed
        }
        defer { sqlite3_close(db) }

        let tables = fetchUserTableNames(db: db)
        var candidates: [Data] = []
        var seen = Set<Data>()
        var sawMasked = false

        for table in tables {
            let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT * FROM \"\(escaped)\";", -1, &stmt, nil) == SQLITE_OK, let stmt else {
                continue
            }
            defer { sqlite3_finalize(stmt) }
            let colCount = sqlite3_column_count(stmt)
            while sqlite3_step(stmt) == SQLITE_ROW {
                for idx in 0..<colCount {
                    guard sqlite3_column_type(stmt, idx) == SQLITE_TEXT,
                          let cText = sqlite3_column_text(stmt, idx) else { continue }
                    let value = String(cString: cText)
                    if isMaskedAuthValue(value) { sawMasked = true }
                    for keyData in extractHex16Keys(from: value) where seen.insert(keyData).inserted {
                        candidates.append(keyData)
                    }
                }
            }
        }

        if !candidates.isEmpty { return candidates }
        if sawMasked { throw MiFitnessSqliteError.authKeyMasked }
        throw MiFitnessSqliteError.noCandidateKeysFound
    }

    public func importAndExtractAuthKeys(
        from sourceDirectory: URL,
        sandboxRoot: URL,
        requireSecurityScope: Bool = false
    ) throws -> [Data] {
        let bundle = try copySynchronizedBundle(
            from: sourceDirectory,
            to: sandboxRoot,
            requireSecurityScope: requireSecurityScope
        )
        defer { cleanupSandbox(bundle) }
        return try extractCandidateAuthKeys(from: bundle)
    }

    public func cleanupSandbox(_ bundle: SynchronizedSqliteBundle) {
        try? fileManager.removeItem(at: bundle.sandboxDirectory)
    }

    private func fetchUserTableNames(db: OpaquePointer) -> [String] {
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%';"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var names: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 0) {
                names.append(String(cString: ptr))
            }
        }
        return names
    }

    private func isMaskedAuthValue(_ text: String) -> Bool {
        let low = text.lowercased()
        return low.contains("****") || low.contains("masked") || low.contains("redacted")
    }

    private func extractHex16Keys(from text: String) -> [Data] {
        let ns = text as NSString
        let matches = Self.hexKeyRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { match -> Data? in
            decodeHex16(ns.substring(with: match.range))
        }
    }

    private func decodeHex16(_ hex: String) -> Data? {
        guard hex.count == 32 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(16)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        return Data(bytes)
    }
}
