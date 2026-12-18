package vn.navi.features.journal

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.core.mock.GeoPoint

class RideJournalTest {

    @Test
    fun recordsRidesAsyncOrdersNewestFirstAndComputesTotals() = runTest {
        val repo = InMemoryRideJournalRepository()
        val controller = RideJournalController(repo, ioDispatcher = Dispatchers.Unconfined, preloadSync = false)
        assertEquals(0, controller.loadAsync().rides.size)

        controller.recordRideAsync(
            RideRecord(
                id = "ride-01",
                title = "Thủ Đức -> Quận 1",
                startedAtMs = 1_000_000L,
                endedAtMs = 1_600_000L,
                distanceM = 6_400,
                maxSpeedKph = 52f,
                avgSpeedKph = 38.4f,
                speedCamsPassed = 2,
                estimatedFuelVnd = 4_500,
                trackPoints = listOf(GeoPoint(10.871245, 106.768912), GeoPoint(10.776912, 106.700934)),
            ),
        )
        controller.recordRideAsync(
            RideRecord(
                id = "ride-02",
                title = "Quận 1 & Cầu Thủ Thiêm <Chiều>",
                startedAtMs = 2_000_000L,
                endedAtMs = 2_300_000L,
                distanceM = 3_600,
                maxSpeedKph = 48f,
                avgSpeedKph = 43.2f,
                speedCamsPassed = 1,
                estimatedFuelVnd = 2_500,
                trackPoints = listOf(GeoPoint(10.776912, 106.700934), GeoPoint(10.773601, 106.756819)),
            ),
        )

        val state = controller.state
        assertEquals(2, state.rides.size)
        assertEquals("ride-02", state.rides.first().id)
        assertEquals(10_000, state.totalDistanceM)
        assertEquals(3, state.totalSpeedCamsPassed)
    }

    @Test
    fun exports6DecimalWgs84Gpx11EscapingXmlAndFilteringInvalidCoords() {
        val ride = RideRecord(
            id = "ride-xml",
            title = "A & B <Thủ Đức> \"Test\"",
            startedAtMs = 1_700_000_000_000L,
            endedAtMs = 1_700_000_600_000L,
            distanceM = 6_400,
            maxSpeedKph = 50f,
            avgSpeedKph = 36f,
            speedCamsPassed = 2,
            estimatedFuelVnd = 4_500,
            trackPoints = listOf(
                GeoPoint(10.776912, 106.700934),
                GeoPoint(Double.NaN, 106.7009),
                GeoPoint(95.0, 200.0),
                GeoPoint(10.871245, 106.768912),
            ),
        )
        val gpx = GpxExporter.export(ride)
        assertTrue(gpx.contains("<gpx version=\"1.1\""))
        assertTrue(gpx.contains("A &amp; B &lt;Thủ Đức&gt; &quot;Test&quot;"))
        assertTrue(gpx.contains("<trkpt lat=\"10.776912\" lon=\"106.700934\"/>"))
        assertTrue(gpx.contains("<trkpt lat=\"10.871245\" lon=\"106.768912\"/>"))
        assertFalse(gpx.contains("NaN"))
        assertFalse(gpx.contains("95.0"))
        assertFalse(gpx.contains("<Thủ Đức>"))
    }
}
