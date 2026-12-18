package vn.navi.features.location

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.decodeUwpFrame
import vn.navi.features.errors.ErrorCatalog

class GnssSensorFusionBridgeTest {

    private lateinit var catalog: ErrorCatalog
    private lateinit var core: StubNaviCoreGateway

    @Before
    fun setUp() {
        val stream = checkNotNull(javaClass.classLoader?.getResourceAsStream("error_catalog.json"))
        catalog = stream.bufferedReader(Charsets.UTF_8).use { ErrorCatalog.fromJson(it.readText()) }
        core = StubNaviCoreGateway.createDefault()
    }

    @Test
    fun prioritizesFlp3DmaPositionWhileMergingGpsDopplerWithUtcSkewTolerance() {
        core.startFreeRide()
        val bridge = GnssSensorFusionBridge(core = core, catalog = catalog)

        bridge.onPressureHpa(1012.4f)
        bridge.onAccelerometer(0.2f, 9.8f, 0.1f)
        bridge.onAccelerometer(0.5f, 10.6f, -0.3f)
        bridge.onGyroscope(0.1f, 0.2f, 0.2f)

        // First FLP 3DMA fix establishes active FLP stream.
        bridge.onFlp3DmaFix(10.7769, 106.7009, accuracyM = 5.5f, bearingDeg = 91f, timestampMs = 1_000L)
        // Subsequent GPS_PROVIDER fix with 250ms forward UTC skew updates Doppler ONLY without overwriting FLP lat/lon.
        bridge.onGpsProviderFix(10.7999, 106.7999, accuracyM = 18f, dopplerSpeedMps = 11.5f, bearingDeg = 90f, timestampMs = 1_250L)
        val snap = bridge.onFlp3DmaFix(10.7770, 106.7010, accuracyM = 5.0f, bearingDeg = 92f, timestampMs = 1_100L)

        assertEquals(10.7770, snap.lastSample!!.lat, 1e-6)
        assertEquals(106.7010, snap.lastSample!!.lon, 1e-6)
        assertEquals(11.5f, snap.lastSample!!.dopplerSpeedMps!!, 1e-3f)
        assertEquals(1012.4f, snap.lastSample!!.pressureHpa!!, 1e-2f)
        assertTrue((snap.lastSample!!.accelVar ?: 0f) > 0f)
        assertTrue((snap.lastSample!!.gyroNorm ?: 0f) > 0f)
        assertNull(snap.weakSignalWarning)

        val pkt = core.pollNextTxFrame(1_100uL)
        assertNotNull(pkt)
        assertEquals(2.toUByte(), decodeUwpFrame(pkt!!.wireBytes).msgType)
    }

    @Test
    fun fallsBackToGpsProviderSanitizesNaNAndDropsStaleDopplerAfter3Seconds() {
        core.startFreeRide()
        val bridge = GnssSensorFusionBridge(core = core, catalog = catalog)

        val nanInput = bridge.onGpsProviderFix(
            lat = 10.8712,
            lon = 106.7689,
            accuracyM = Float.NaN,
            dopplerSpeedMps = Float.NaN,
            bearingDeg = 180f,
            timestampMs = 2_000L,
        )
        assertNull("NaN Doppler must never leak into SensorSample", nanInput.lastSample!!.dopplerSpeedMps)
        assertEquals("GNSS_SIGNAL_WEAK", nanInput.weakSignalWarning?.code)

        bridge.onGpsProviderFix(10.8713, 106.7690, accuracyM = 8f, dopplerSpeedMps = 9.0f, bearingDeg = 180f, timestampMs = 3_000L)
        val stale = bridge.onFlp3DmaFix(10.8714, 106.7691, accuracyM = 6f, bearingDeg = 180f, timestampMs = 7_500L)
        assertNull("Doppler older than 3000ms must expire", stale.lastSample!!.dopplerSpeedMps)

        bridge.reset()
        assertNull(bridge.state.lastSample)
        assertEquals(0, bridge.state.samplesPushed)
    }

    @Test
    fun enforcesZeroSpamIdleWatchSilenceWhenTripStateIsIdle() {
        val bridge = GnssSensorFusionBridge(core = core, catalog = catalog)
        bridge.onFlp3DmaFix(10.7769, 106.7009, accuracyM = 5f, bearingDeg = 0f, timestampMs = 3_000L)
        assertNull("Must emit 0 watch TX packets while IDLE", core.pollNextTxFrame(3_000uL))
    }
}
