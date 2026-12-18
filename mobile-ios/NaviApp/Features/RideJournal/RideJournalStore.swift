import Combine
import Foundation
import SQLite3

public struct RideWaypoint: Codable, Equatable, Sendable {
    public let lat: Double
    public let lon: Double
    public let timestamp: Date

    public init(lat: Double, lon: Double, timestamp: Date) {
        self.lat = lat; self.lon = lon; self.timestamp = timestamp
    }
}

public struct RideRecord: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let startedAt: Date
    public let endedAt: Date
    public let distanceKm: Double
    public let movingSeconds: Int
    public let stoppedSeconds: Int
    public let avgSpeedKph: Double
    public let maxSpeedKph: Double
    public let speedCamsPassed: Int
    public let estimatedFuelLiters: Double
    public let estimatedEnergyKwh: Double
    public let waypoints: [RideWaypoint]

    public init(
        id: String, title: String, startedAt: Date, endedAt: Date,
        distanceKm: Double, movingSeconds: Int, stoppedSeconds: Int,
        avgSpeedKph: Double, maxSpeedKph: Double, speedCamsPassed: Int,
        estimatedFuelLiters: Double, estimatedEnergyKwh: Double, waypoints: [RideWaypoint]
    ) {
        self.id = id; self.title = title; self.startedAt = startedAt; self.endedAt = endedAt
        self.distanceKm = distanceKm; self.movingSeconds = movingSeconds; self.stoppedSeconds = stoppedSeconds
        self.avgSpeedKph = avgSpeedKph; self.maxSpeedKph = maxSpeedKph; self.speedCamsPassed = speedCamsPassed
        self.estimatedFuelLiters = estimatedFuelLiters; self.estimatedEnergyKwh = estimatedEnergyKwh
        self.waypoints = waypoints
    }
}

public struct ParkedVehiclePin: Codable, Equatable, Sendable {
    public let lat: Double
    public let lon: Double
    public let savedAt: Date
    public let noteVi: String

    public init(lat: Double, lon: Double, savedAt: Date, noteVi: String) {
        self.lat = lat; self.lon = lon; self.savedAt = savedAt; self.noteVi = noteVi
    }
}

public enum RideJournalError: Error, Equatable {
    case openFailed
    case statementFailed
}

public final class SQLiteRideJournalStore {
    private static let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private var db: OpaquePointer?

    public init(databaseURL: URL) throws {
        var handle: OpaquePointer?
        guard sqlite3_open(databaseURL.path, &handle) == SQLITE_OK, let handle else {
            if let handle { sqlite3_close(handle) }
            throw RideJournalError.openFailed
        }
        self.db = handle
        try createTables()
    }

    deinit {
        close()
    }

    public func close() {
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    private func requireOpenDb() throws -> OpaquePointer {
        guard let db else { throw RideJournalError.statementFailed }
        return db
    }

    private func columnString(_ stmt: OpaquePointer, _ idx: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: ptr)
    }

    private func createTables() throws {
        let sql = """
        CREATE TABLE IF NOT EXISTS rides (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            started_at REAL NOT NULL,
            ended_at REAL NOT NULL,
            distance_km REAL NOT NULL,
            moving_s INTEGER NOT NULL,
            stopped_s INTEGER NOT NULL,
            avg_kph REAL NOT NULL,
            max_kph REAL NOT NULL,
            cams_passed INTEGER NOT NULL,
            fuel_l REAL NOT NULL,
            energy_kwh REAL NOT NULL,
            waypoints_json TEXT NOT NULL
        );
        CREATE TABLE IF NOT EXISTS parked_pin (
            id INTEGER PRIMARY KEY CHECK (id = 1),
            lat REAL NOT NULL,
            lon REAL NOT NULL,
            saved_at REAL NOT NULL,
            note_vi TEXT NOT NULL
        );
        """
        guard sqlite3_exec(try requireOpenDb(), sql, nil, nil, nil) == SQLITE_OK else {
            throw RideJournalError.statementFailed
        }
    }

    public func saveRide(_ ride: RideRecord) throws {
        let sql = """
        INSERT OR REPLACE INTO rides
        (id, title, started_at, ended_at, distance_km, moving_s, stopped_s, avg_kph, max_kph, cams_passed, fuel_l, energy_kwh, waypoints_json)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(try requireOpenDb(), sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw RideJournalError.statementFailed
        }
        defer { sqlite3_finalize(stmt) }

        let validWaypoints = ride.waypoints.filter {
            $0.lat.isFinite && $0.lon.isFinite && (-90.0...90.0).contains($0.lat) && (-180.0...180.0).contains($0.lon)
        }
        let wpData = (try? JSONEncoder().encode(validWaypoints)) ?? Data("[]".utf8)
        let wpJson = String(data: wpData, encoding: .utf8) ?? "[]"

        sqlite3_bind_text(stmt, 1, ride.id, -1, Self.sqliteTransient)
        sqlite3_bind_text(stmt, 2, ride.title, -1, Self.sqliteTransient)
        sqlite3_bind_double(stmt, 3, ride.startedAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 4, ride.endedAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 5, ride.distanceKm)
        sqlite3_bind_int64(stmt, 6, Int64(ride.movingSeconds))
        sqlite3_bind_int64(stmt, 7, Int64(ride.stoppedSeconds))
        sqlite3_bind_double(stmt, 8, ride.avgSpeedKph)
        sqlite3_bind_double(stmt, 9, ride.maxSpeedKph)
        sqlite3_bind_int64(stmt, 10, Int64(ride.speedCamsPassed))
        sqlite3_bind_double(stmt, 11, ride.estimatedFuelLiters)
        sqlite3_bind_double(stmt, 12, ride.estimatedEnergyKwh)
        sqlite3_bind_text(stmt, 13, wpJson, -1, Self.sqliteTransient)

        guard sqlite3_step(stmt) == SQLITE_DONE else { throw RideJournalError.statementFailed }
    }

    public func fetchRides() throws -> [RideRecord] {
        let sql = "SELECT id, title, started_at, ended_at, distance_km, moving_s, stopped_s, avg_kph, max_kph, cams_passed, fuel_l, energy_kwh, waypoints_json FROM rides ORDER BY started_at DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(try requireOpenDb(), sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw RideJournalError.statementFailed
        }
        defer { sqlite3_finalize(stmt) }

        var rows: [RideRecord] = []
        var rc = sqlite3_step(stmt)
        while rc == SQLITE_ROW {
            let id = columnString(stmt, 0)
            let title = columnString(stmt, 1)
            let wpStr = columnString(stmt, 12)
            let waypoints = (try? JSONDecoder().decode([RideWaypoint].self, from: Data(wpStr.utf8))) ?? []
            rows.append(RideRecord(
                id: id, title: title,
                startedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
                endedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3)),
                distanceKm: sqlite3_column_double(stmt, 4),
                movingSeconds: Int(sqlite3_column_int64(stmt, 5)),
                stoppedSeconds: Int(sqlite3_column_int64(stmt, 6)),
                avgSpeedKph: sqlite3_column_double(stmt, 7),
                maxSpeedKph: sqlite3_column_double(stmt, 8),
                speedCamsPassed: Int(sqlite3_column_int64(stmt, 9)),
                estimatedFuelLiters: sqlite3_column_double(stmt, 10),
                estimatedEnergyKwh: sqlite3_column_double(stmt, 11),
                waypoints: waypoints
            ))
            rc = sqlite3_step(stmt)
        }
        guard rc == SQLITE_DONE else { throw RideJournalError.statementFailed }
        return rows
    }

    @discardableResult
    public func pruneRides(olderThanDays days: Int, referenceDate: Date = Date()) throws -> Int {
        let cutoff = referenceDate.timeIntervalSince1970 - Double(max(1, days)) * 86_400.0
        let openDb = try requireOpenDb()
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(openDb, "DELETE FROM rides WHERE started_at < ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw RideJournalError.statementFailed
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, cutoff)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw RideJournalError.statementFailed }
        return Int(sqlite3_changes(openDb))
    }

    public func deleteAllRides() throws {
        guard sqlite3_exec(try requireOpenDb(), "DELETE FROM rides;", nil, nil, nil) == SQLITE_OK else {
            throw RideJournalError.statementFailed
        }
    }

    public func saveParkedPin(_ pin: ParkedVehiclePin) throws {
        let sql = "INSERT OR REPLACE INTO parked_pin (id, lat, lon, saved_at, note_vi) VALUES (1, ?, ?, ?, ?);"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(try requireOpenDb(), sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw RideJournalError.statementFailed
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_double(stmt, 1, pin.lat)
        sqlite3_bind_double(stmt, 2, pin.lon)
        sqlite3_bind_double(stmt, 3, pin.savedAt.timeIntervalSince1970)
        sqlite3_bind_text(stmt, 4, pin.noteVi, -1, Self.sqliteTransient)
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw RideJournalError.statementFailed }
    }

    public func fetchParkedPin() throws -> ParkedVehiclePin? {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(try requireOpenDb(), "SELECT lat, lon, saved_at, note_vi FROM parked_pin WHERE id = 1;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw RideJournalError.statementFailed
        }
        defer { sqlite3_finalize(stmt) }
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_DONE { return nil }
        guard rc == SQLITE_ROW else { throw RideJournalError.statementFailed }
        return ParkedVehiclePin(
            lat: sqlite3_column_double(stmt, 0),
            lon: sqlite3_column_double(stmt, 1),
            savedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2)),
            noteVi: columnString(stmt, 3)
        )
    }

    public func clearParkedPin() throws {
        guard sqlite3_exec(try requireOpenDb(), "DELETE FROM parked_pin WHERE id = 1;", nil, nil, nil) == SQLITE_OK else {
            throw RideJournalError.statementFailed
        }
    }
}

public enum RideGPXExporter {
    public static func exportGPX(ride: RideRecord) -> String {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime]
        let posix = Locale(identifier: "en_US_POSIX")
        var lines: [String] = [
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>",
            "<gpx version=\"1.1\" creator=\"Navi\" xmlns=\"http://www.topografix.com/GPX/1/1\">",
            "  <trk>",
            "    <name>\(xmlEscape(ride.title))</name>",
            "    <trkseg>",
        ]
        for wp in ride.waypoints where wp.lat.isFinite && wp.lon.isFinite && (-90.0...90.0).contains(wp.lat) && (-180.0...180.0).contains(wp.lon) {
            lines.append(String(format: "      <trkpt lat=\"%.6f\" lon=\"%.6f\"><time>%@</time></trkpt>", locale: posix, wp.lat, wp.lon, fmt.string(from: wp.timestamp)))
        }
        lines.append(contentsOf: ["    </trkseg>", "  </trk>", "</gpx>"])
        return lines.joined(separator: "\n")
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}
