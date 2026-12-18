package vn.navi.features.dashboard

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import vn.navi.core.NaviCoreGateway
import vn.navi.core.StubNaviCoreGateway
import vn.navi.core.mock.HapticPreset
import vn.navi.core.mock.HapticSettings

class WatchDashboardTest {

    @Test
    fun clampsTypographyRouteColorAndRotationInsideDesignTokenSafeArea() {
        val core = StubNaviCoreGateway.createDefault()
        val controller = WatchDashboardController(core = core)

        controller.setClockPx(12)
        assertEquals(24, controller.state.clockPx)
        controller.setClockPx(99)
        assertEquals(36, controller.state.clockPx)

        controller.setStreetPx(8)
        assertEquals(18, controller.state.streetPx)
        controller.setStreetPx(70)
        assertEquals(30, controller.state.streetPx)

        controller.setRouteColorIndex(-1)
        assertEquals(0, controller.state.routeColorIndex)
        controller.setRouteColorIndex(99)
        assertEquals(4, controller.state.routeColorIndex)

        controller.setRotationDeg(90)
        assertEquals(90, controller.state.rotationDeg)
        controller.setRotationDeg(45)
        assertEquals(90, controller.state.rotationDeg)
    }

    @Test
    fun forwardsFullHapticMatrixWithClampedCooldownAndStrengthToCoreGateway() {
        val base = StubNaviCoreGateway.createDefault()
        var pushedHaptic: HapticSettings? = null
        val spyCore = object : NaviCoreGateway by base {
            override fun setHapticSettings(settings: HapticSettings) {
                pushedHaptic = settings
                base.setHapticSettings(settings)
            }
        }
        val controller = WatchDashboardController(core = spyCore)

        controller.updateHapticPreset(HapticPreset.DRIVER_FOCUS)
        controller.setHapticChannels(turns = true, speedCam = true, overSpeed = false, calls = true)
        controller.setHapticStrength(9)
        controller.updateHapticCooldown(4)

        assertNotNull(pushedHaptic)
        assertEquals(HapticPreset.DRIVER_FOCUS, pushedHaptic!!.preset)
        assertEquals(15.toUByte(), pushedHaptic!!.cooldownS)
        assertEquals(3.toUByte(), pushedHaptic!!.strengthLevel)
        assertFalse(pushedHaptic!!.overspeedEnabled)
        assertTrue(pushedHaptic!!.callsEnabled)

        controller.selectStyle(WatchDisplayStyle.LANE_HUD_3D)
        assertEquals(WatchDisplayStyle.LANE_HUD_3D, controller.state.style)

        controller.selectSleepMode(WatchSleepMode.DIM_SLEEP)
        assertEquals(WatchSleepMode.DIM_SLEEP, controller.state.sleepMode)
        controller.selectSleepMode(WatchSleepMode.AUTO_ECO)
        assertTrue(controller.state.ecoHintVi.contains("Eco"))
    }

    @Test
    fun restrictsManualPingStrictlyToForegroundDashboardPerIdleSilencePolicy() {
        val core = StubNaviCoreGateway.createDefault()
        val controller = WatchDashboardController(core = core)

        assertFalse(controller.requestManualPing(isDashboardInForeground = false))
        assertEquals(0, controller.state.foregroundPingCount)

        assertTrue(controller.requestManualPing(isDashboardInForeground = true))
        assertEquals(1, controller.state.foregroundPingCount)
    }
}
