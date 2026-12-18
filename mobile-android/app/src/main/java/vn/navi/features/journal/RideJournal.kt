package vn.navi.features.journal

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import java.util.Locale
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import vn.navi.core.mock.GeoPoint

data class RideRecord(
    val id: String,
    val title: String,
    val startedAtMs: Long,
    val endedAtMs: Long,
    val distanceM: Int,
    val maxSpeedKph: Float,
    val avgSpeedKph: Float,
    val speedCamsPassed: Int,
    val estimatedFuelVnd: Int,
    val trackPoints: List<GeoPoint>,
)

interface RideJournalRepository {
    fun save(record: RideRecord)
    fun listAll(): List<RideRecord>
}

class InMemoryRideJournalRepository : RideJournalRepository {
    private val lock = Any()
    private val records = LinkedHashMap<String, RideRecord>()

    override fun save(record: RideRecord) = synchronized(lock) {
        records[record.id] = record
    }

    override fun listAll(): List<RideRecord> = synchronized(lock) {
        records.values.sortedByDescending { it.startedAtMs }
    }
}

class SqliteRideJournalRepository(context: Context) :
    SQLiteOpenHelper(context, DB_NAME, null, DB_VERSION),
    RideJournalRepository {
    private val dbLock = Any()

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL(
            """CREATE TABLE rides (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                started_at_ms INTEGER NOT NULL,
                ended_at_ms INTEGER NOT NULL,
                distance_m INTEGER NOT NULL,
                max_speed_kph REAL NOT NULL,
                avg_speed_kph REAL NOT NULL,
                speed_cams_passed INTEGER NOT NULL,
                estimated_fuel_vnd INTEGER NOT NULL,
                track_csv TEXT NOT NULL
            )""".trimIndent(),
        )
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    override fun save(record: RideRecord) = synchronized(dbLock) {
        val validPoints = record.trackPoints.filter {
            it.lat.isFinite() && it.lon.isFinite() && it.lat in -90.0..90.0 && it.lon in -180.0..180.0
        }
        val values = ContentValues().apply {
            put("id", record.id)
            put("title", record.title)
            put("started_at_ms", record.startedAtMs)
            put("ended_at_ms", record.endedAtMs)
            put("distance_m", record.distanceM)
            put("max_speed_kph", record.maxSpeedKph)
            put("avg_speed_kph", record.avgSpeedKph)
            put("speed_cams_passed", record.speedCamsPassed)
            put("estimated_fuel_vnd", record.estimatedFuelVnd)
            put("track_csv", validPoints.joinToString(";") { "${it.lat},${it.lon}" })
        }
        writableDatabase.insertWithOnConflict("rides", null, values, SQLiteDatabase.CONFLICT_REPLACE)
        Unit
    }

    override fun listAll(): List<RideRecord> = synchronized(dbLock) {
        val list = mutableListOf<RideRecord>()
        readableDatabase.query("rides", COLUMNS, null, null, null, null, "started_at_ms DESC").use { c ->
            val idxId = c.getColumnIndexOrThrow("id")
            val idxTitle = c.getColumnIndexOrThrow("title")
            val idxStart = c.getColumnIndexOrThrow("started_at_ms")
            val idxEnd = c.getColumnIndexOrThrow("ended_at_ms")
            val idxDist = c.getColumnIndexOrThrow("distance_m")
            val idxMax = c.getColumnIndexOrThrow("max_speed_kph")
            val idxAvg = c.getColumnIndexOrThrow("avg_speed_kph")
            val idxCam = c.getColumnIndexOrThrow("speed_cams_passed")
            val idxFuel = c.getColumnIndexOrThrow("estimated_fuel_vnd")
            val idxTrack = c.getColumnIndexOrThrow("track_csv")
            while (c.moveToNext()) {
                val trackRaw = c.getString(idxTrack).orEmpty()
                val pts = trackRaw.split(';').mapNotNull { pair ->
                    val parts = pair.split(',')
                    if (parts.size == 2) {
                        val lat = parts[0].toDoubleOrNull()
                        val lon = parts[1].toDoubleOrNull()
                        if (lat != null && lon != null && lat.isFinite() && lon.isFinite() &&
                            lat in -90.0..90.0 && lon in -180.0..180.0
                        ) {
                            GeoPoint(lat, lon)
                        } else null
                    } else null
                }
                list.add(
                    RideRecord(
                        id = c.getString(idxId),
                        title = c.getString(idxTitle),
                        startedAtMs = c.getLong(idxStart),
                        endedAtMs = c.getLong(idxEnd),
                        distanceM = c.getInt(idxDist),
                        maxSpeedKph = c.getFloat(idxMax),
                        avgSpeedKph = c.getFloat(idxAvg),
                        speedCamsPassed = c.getInt(idxCam),
                        estimatedFuelVnd = c.getInt(idxFuel),
                        trackPoints = pts,
                    ),
                )
            }
        }
        list
    }

    companion object {
        private const val DB_NAME = "navi_ride_journal.db"
        private const val DB_VERSION = 1
        private val COLUMNS = arrayOf(
            "id", "title", "started_at_ms", "ended_at_ms", "distance_m",
            "max_speed_kph", "avg_speed_kph", "speed_cams_passed", "estimated_fuel_vnd", "track_csv",
        )
    }
}

data class RideJournalUiState(
    val rides: List<RideRecord> = emptyList(),
    val totalDistanceM: Int = 0,
    val totalSpeedCamsPassed: Int = 0,
    val lastExportedGpx: String? = null,
)

class RideJournalController(
    private val repository: RideJournalRepository,
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    preloadSync: Boolean = true,
) {
    @Volatile
    var state: RideJournalUiState = if (preloadSync) computeState(repository.listAll(), null) else RideJournalUiState()
        private set

    suspend fun loadAsync(): RideJournalUiState {
        val loaded = withContext(ioDispatcher) { repository.listAll() }
        val next = computeState(loaded, state.lastExportedGpx)
        state = next
        return next
    }

    fun recordRide(record: RideRecord): RideJournalUiState {
        repository.save(record)
        state = computeState(repository.listAll(), state.lastExportedGpx)
        return state
    }

    suspend fun recordRideAsync(record: RideRecord): RideJournalUiState {
        val loaded = withContext(ioDispatcher) {
            repository.save(record)
            repository.listAll()
        }
        val next = computeState(loaded, state.lastExportedGpx)
        state = next
        return next
    }

    fun exportGpx(rideId: String): String? {
        val ride = state.rides.firstOrNull { it.id == rideId } ?: return null
        val gpx = GpxExporter.export(ride)
        state = state.copy(lastExportedGpx = gpx)
        return gpx
    }

    private fun computeState(rides: List<RideRecord>, lastGpx: String?): RideJournalUiState =
        RideJournalUiState(
            rides = rides,
            totalDistanceM = rides.sumOf { it.distanceM.coerceAtLeast(0) },
            totalSpeedCamsPassed = rides.sumOf { it.speedCamsPassed.coerceAtLeast(0) },
            lastExportedGpx = lastGpx,
        )
}

object GpxExporter {
    fun export(record: RideRecord): String = buildString {
        appendLine("""<?xml version="1.0" encoding="UTF-8"?>""")
        appendLine("""<gpx version="1.1" creator="Navi" xmlns="http://www.topografix.com/GPX/1/1">""")
        appendLine("  <trk>")
        appendLine("    <name>${escapeXml(record.title)}</name>")
        appendLine("    <trkseg>")
        for (pt in record.trackPoints) {
            if (!pt.lat.isFinite() || !pt.lon.isFinite()) continue
            if (pt.lat !in -90.0..90.0 || pt.lon !in -180.0..180.0) continue
            val lat = String.format(Locale.US, "%.6f", pt.lat)
            val lon = String.format(Locale.US, "%.6f", pt.lon)
            appendLine("""      <trkpt lat="$lat" lon="$lon"/>""")
        }
        appendLine("    </trkseg>")
        appendLine("  </trk>")
        appendLine("</gpx>")
    }

    private fun escapeXml(raw: String): String = raw
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
        .replace("'", "&apos;")
}
