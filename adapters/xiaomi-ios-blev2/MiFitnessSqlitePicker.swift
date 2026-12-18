import Foundation
import SQLite3
#if canImport(UIKit)
import UIKit
import UniformTypeIdentifiers
#endif

public enum MiFitnessSqliteError: Error, Equatable, Sendable {
    case missingManifestSqlite, missingWalCompanion, missingShmCompanion
    case invalidSqliteHeader, securityScopeDenied, copyFailed
    case sqliteOpenFailed, authKeyMasked, noCandidateKeysFound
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
    private static let streamChunkBytes = 64 * 1024
    private static let hexKeyRegex = try! NSRegularExpression(pattern: "(?<![0-9A-Fa-f])[0-9A-Fa-f]{32}(?![0-9A-Fa-f])")
    private static let authColHints = ["auth", "key", "token", "secret", "ble", "bind", "encrypt"]
    private static let structuredColHints = ["detail", "extra", "json", "data", "value", "config", "info"]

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
        if requireSecurityScope && !accessed { throw MiFitnessSqliteError.securityScopeDenied }
        defer { if accessed { sourceDirectory.stopAccessingSecurityScopedResource() } }

        let destDir = sandboxRoot.appendingPathComponent("mi_sync_\(UUID().uuidString)", isDirectory: true)
        let dstManifest = destDir.appendingPathComponent(Self.manifestFileName)
        let dstWal = destDir.appendingPathComponent(Self.walFileName)
        let dstShm = destDir.appendingPathComponent(Self.shmFileName)

        var coordinatorError: NSError?
        var innerError: MiFitnessSqliteError?
        var copiedBytes: Int64 = 0

        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: sourceDirectory, options: [], error: &coordinatorError) { coordinatedDir in
            let srcManifest = coordinatedDir.appendingPathComponent(Self.manifestFileName)
            let srcWal = coordinatedDir.appendingPathComponent(Self.walFileName)
            let srcShm = coordinatedDir.appendingPathComponent(Self.shmFileName)

            guard self.isRegularReadableFile(at: srcManifest) else { innerError = .missingManifestSqlite; return }
            guard self.isRegularReadableFile(at: srcWal) else { innerError = .missingWalCompanion; return }
            guard self.isRegularReadableFile(at: srcShm) else { innerError = .missingShmCompanion; return }

            do {
                try self.fileManager.createDirectory(at: destDir, withIntermediateDirectories: true)
                let pairs: [(URL, URL)] = [(srcManifest, dstManifest), (srcWal, dstWal), (srcShm, dstShm)]
                for (src, dst) in pairs {
                    copiedBytes += try self.streamCopyProtectedFile(from: src, to: dst)
                }
            } catch {
                innerError = .copyFailed
            }
        }

        if let typedErr = innerError {
            try? fileManager.removeItem(at: destDir)
            throw typedErr
        }
        if coordinatorError != nil {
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
            sandboxDirectory: destDir, manifestURL: dstManifest,
            walURL: dstWal, shmURL: dstShm, totalCopiedBytes: copiedBytes
        )
    }

    public func extractCandidateAuthKeys(from bundle: SynchronizedSqliteBundle) throws -> [Data] {
        guard isRegularReadableFile(at: bundle.manifestURL) else { throw MiFitnessSqliteError.missingManifestSqlite }
        guard isRegularReadableFile(at: bundle.walURL) else { throw MiFitnessSqliteError.missingWalCompanion }
        guard isRegularReadableFile(at: bundle.shmURL) else { throw MiFitnessSqliteError.missingShmCompanion }

        var db: OpaquePointer?
        // Open private sandbox copy read-write so SQLite replays WAL + SHM cleanly
        guard sqlite3_open_v2(bundle.manifestURL.path, &db, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db else {
            if let db { sqlite3_close(db) }
            throw MiFitnessSqliteError.sqliteOpenFailed
        }
        defer { sqlite3_close(db) }

        let tables = try fetchUserTableNames(db: db)
        var authCandidates: [Data] = [], structuredCandidates: [Data] = [], fallbackCandidates: [Data] = []
        var seenAuth = Set<Data>(), seenStructured = Set<Data>(), seenFallback = Set<Data>()
        var sawMaskedInAuthColumn = false, sawMaskedInStructuredColumn = false

        for table in tables {
            let escaped = table.replacingOccurrences(of: "\"", with: "\"\"")
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT * FROM \"\(escaped)\";", -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw MiFitnessSqliteError.sqliteOpenFailed
            }
            defer { sqlite3_finalize(stmt) }
            let colCount = sqlite3_column_count(stmt)
            let colKinds = (0..<colCount).map { idx -> (isAuth: Bool, isStructured: Bool) in
                let colName = sqlite3_column_name(stmt, idx).map { String(cString: $0).lowercased() } ?? ""
                return (
                    Self.authColHints.contains { colName.contains($0) },
                    Self.structuredColHints.contains { colName.contains($0) }
                )
            }

            var rc = sqlite3_step(stmt)
            while rc == SQLITE_ROW {
                for idx in 0..<colCount {
                    let kind = colKinds[Int(idx)]
                    let colType = sqlite3_column_type(stmt, idx)
                    if colType == SQLITE_BLOB, kind.isAuth, sqlite3_column_bytes(stmt, idx) == 16,
                       let blobPtr = sqlite3_column_blob(stmt, idx) {
                        let keyData = Data(bytes: blobPtr, count: 16)
                        if seenAuth.insert(keyData).inserted { authCandidates.append(keyData) }
                        continue
                    }
                    guard colType == SQLITE_TEXT, let cText = sqlite3_column_text(stmt, idx) else { continue }
                    let value = String(cString: cText)
                    if isMaskedAuthValue(value, isAuthColumn: kind.isAuth, isStructuredColumn: kind.isStructured) {
                        if kind.isAuth { sawMaskedInAuthColumn = true } else { sawMaskedInStructuredColumn = true }
                    }
                    for keyData in extractHex16Keys(from: value) {
                        if kind.isAuth {
                            if seenAuth.insert(keyData).inserted { authCandidates.append(keyData) }
                        } else if kind.isStructured {
                            if seenStructured.insert(keyData).inserted { structuredCandidates.append(keyData) }
                        } else if seenFallback.insert(keyData).inserted {
                            fallbackCandidates.append(keyData)
                        }
                    }
                }
                rc = sqlite3_step(stmt)
            }
            guard rc == SQLITE_DONE else { throw MiFitnessSqliteError.sqliteOpenFailed }
        }

        func mergeUnique(_ lists: [[Data]]) -> [Data] {
            var out: [Data] = [], emitted = Set<Data>()
            for list in lists { for k in list where emitted.insert(k).inserted { out.append(k) } }
            return out
        }
        if !authCandidates.isEmpty { return mergeUnique([authCandidates, structuredCandidates, fallbackCandidates]) }
        if sawMaskedInAuthColumn || sawMaskedInStructuredColumn { throw MiFitnessSqliteError.authKeyMasked }
        if !structuredCandidates.isEmpty { return mergeUnique([structuredCandidates, fallbackCandidates]) }
        if !fallbackCandidates.isEmpty { return fallbackCandidates }
        throw MiFitnessSqliteError.noCandidateKeysFound
    }

    public func importAndExtractAuthKeys(
        from sourceDirectory: URL,
        sandboxRoot: URL,
        requireSecurityScope: Bool = false
    ) throws -> [Data] {
        let bundle = try copySynchronizedBundle(
            from: sourceDirectory, to: sandboxRoot, requireSecurityScope: requireSecurityScope
        )
        defer { cleanupSandbox(bundle) }
        return try extractCandidateAuthKeys(from: bundle)
    }

    public func cleanupSandbox(_ bundle: SynchronizedSqliteBundle) {
        try? fileManager.removeItem(at: bundle.sandboxDirectory)
    }

    private func isRegularReadableFile(at url: URL) -> Bool {
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDir), !isDir.boolValue else { return false }
        let values = try? url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        if values?.isSymbolicLink == true { return false }
        return values?.isRegularFile ?? false
    }

    private func streamCopyProtectedFile(from source: URL, to destination: URL) throws -> Int64 {
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        guard fileManager.createFile(
            atPath: destination.path,
            contents: nil,
            attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
        ) else { throw MiFitnessSqliteError.copyFailed }
        let writer = try FileHandle(forWritingTo: destination)
        defer { try? writer.close() }

        var total: Int64 = 0
        while true {
            let copied = try autoreleasepool { () throws -> Int? in
                guard let chunk = try reader.read(upToCount: Self.streamChunkBytes), !chunk.isEmpty else {
                    return nil
                }
                try writer.write(contentsOf: chunk)
                return chunk.count
            }
            guard let copied else { break }
            total += Int64(copied)
        }
        return total
    }

    private func fetchUserTableNames(db: OpaquePointer) throws -> [String] {
        var stmt: OpaquePointer?
        let sql = "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND UPPER(COALESCE(sql, '')) NOT LIKE 'CREATE VIRTUAL TABLE%';"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw MiFitnessSqliteError.sqliteOpenFailed
        }
        defer { sqlite3_finalize(stmt) }
        var names: [String] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            if let ptr = sqlite3_column_text(stmt, 0) { names.append(String(cString: ptr)) }
            rc = sqlite3_step(stmt)
        }
        guard rc == SQLITE_DONE else { throw MiFitnessSqliteError.sqliteOpenFailed }
        return names
    }

    private func isMaskedAuthValue(_ text: String, isAuthColumn: Bool, isStructuredColumn: Bool) -> Bool {
        let low = text.lowercased()
        let hasMaskToken = low.contains("****") || low.contains("masked") || low.contains("redacted")
        guard hasMaskToken else { return false }
        if isAuthColumn { return true }
        if isStructuredColumn {
            return Self.authColHints.contains { low.contains($0) }
        }
        return false
    }

    private func extractHex16Keys(from text: String) -> [Data] {
        let ns = text as NSString
        let matches = Self.hexKeyRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { decodeHex16(ns.substring(with: $0.range)) }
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
