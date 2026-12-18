package vn.navi.features.dashboard

import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.HapticPreset
import vn.navi.core.mock.HapticSettings

enum class WatchDisplayStyle(val labelVi: String) {
    MAP_VISUAL("Bản đồ trực quan"),
    ARROW_MINIMAL("Mũi tên tối giản"),
    LANE_HUD_3D("3D Lane HUD"),
    RADAR_SPLIT_SPORT("Radar & Sport"),
}

enum class WatchSleepMode(val labelVi: String) {
    ALWAYS_ON("Luôn sáng"),
    AUTO_ECO("Auto Eco (> 800m)"),
    DIM_SLEEP("Mờ tiết kiệm 75–80%"),
    OLED_TRUE_BLACK("OLED Đen tiết kiệm pin"),
}

data class WatchDashboardState(
    val connectedModelName: String = "Xiaomi Smart Band 9 (Mô phỏng)",
    val watchBatteryPct: Int = 84,
    val freeStorageMb: Int = 18,
    val watchAppVersion: String = "1.0.0",
    val style: WatchDisplayStyle = WatchDisplayStyle.MAP_VISUAL,
    val sleepMode: WatchSleepMode = WatchSleepMode.AUTO_ECO,
    val clockPx: Int = DEFAULT_CLOCK_PX,
    val streetPx: Int = DEFAULT_STREET_PX,
    val routeColorIndex: Int = 0,
    val rotationDeg: Int = 0,
    val hapticMasterEnabled: Boolean = true,
    val hapticPreset: HapticPreset = HapticPreset.FULL,
    val hapticTurnsEnabled: Boolean = true,
    val hapticSpeedCamEnabled: Boolean = true,
    val hapticOverSpeedEnabled: Boolean = true,
    val hapticCallsEnabled: Boolean = true,
    val hapticStrength: Int = 2,
    val hapticCooldownS: Int = MIN_HAPTIC_COOLDOWN_S,
    val foregroundPingCount: Int = 0,
    val ecoHintVi: String = ECO_HINT_TEXT,
    val statusNoticeVi: String? = null,
) {
    companion object {
        const val MIN_CLOCK_PX: Int = 24
        const val MAX_CLOCK_PX: Int = 36
        const val DEFAULT_CLOCK_PX: Int = 26
        const val MIN_STREET_PX: Int = 18
        const val MAX_STREET_PX: Int = 30
        const val DEFAULT_STREET_PX: Int = 24
        const val MIN_HAPTIC_COOLDOWN_S: Int = 15
        const val MAX_HAPTIC_COOLDOWN_S: Int = 60
        const val MIN_HAPTIC_STRENGTH: Int = 1
        const val MAX_HAPTIC_STRENGTH: Int = 3
        val ALLOWED_ROTATIONS: Set<Int> = setOf(0, 90, 180, 270)
        val ROUTE_COLORS_HEX: List<String> = listOf("#2979FF", "#00E676", "#FFD600", "#FF6D00", "#AA00FF")
        val ROUTE_COLORS_LABEL_VI: List<String> = listOf("Xanh dương", "Xanh lá", "Vàng", "Cam", "Tím")
        const val ECO_HINT_TEXT: String = "Eco • Ẩn bản đồ đoạn thẳng > 800m, tự bật khi sắp rẽ"
    }
}

class WatchDashboardController(
    private val core: NaviCoreGateway,
) {
    var state: WatchDashboardState = WatchDashboardState()
        private set

    fun selectStyle(style: WatchDisplayStyle): WatchDashboardState {
        state = state.copy(style = style)
        return state
    }

    fun selectSleepMode(mode: WatchSleepMode): WatchDashboardState {
        state = state.copy(sleepMode = mode)
        return state
    }

    fun setClockPx(rawPx: Int): WatchDashboardState {
        state = state.copy(clockPx = rawPx.coerceIn(WatchDashboardState.MIN_CLOCK_PX, WatchDashboardState.MAX_CLOCK_PX))
        return state
    }

    fun setStreetPx(rawPx: Int): WatchDashboardState {
        state = state.copy(streetPx = rawPx.coerceIn(WatchDashboardState.MIN_STREET_PX, WatchDashboardState.MAX_STREET_PX))
        return state
    }

    fun setRouteColorIndex(index: Int): WatchDashboardState {
        val maxIdx = WatchDashboardState.ROUTE_COLORS_HEX.lastIndex
        state = state.copy(routeColorIndex = index.coerceIn(0, maxIdx))
        return state
    }

    fun setRotationDeg(deg: Int): WatchDashboardState {
        if (deg in WatchDashboardState.ALLOWED_ROTATIONS) {
            state = state.copy(rotationDeg = deg)
        }
        return state
    }

    fun setHapticMaster(enabled: Boolean): WatchDashboardState {
        val nextPreset = when {
            !enabled -> HapticPreset.OFF
            state.hapticPreset == HapticPreset.OFF -> HapticPreset.FULL
            else -> state.hapticPreset
        }
        state = state.copy(hapticMasterEnabled = enabled, hapticPreset = nextPreset)
        pushHapticToCore()
        return state
    }

    fun setHapticChannels(
        turns: Boolean = state.hapticTurnsEnabled,
        speedCam: Boolean = state.hapticSpeedCamEnabled,
        overSpeed: Boolean = state.hapticOverSpeedEnabled,
        calls: Boolean = state.hapticCallsEnabled,
    ): WatchDashboardState {
        state = state.copy(
            hapticTurnsEnabled = turns,
            hapticSpeedCamEnabled = speedCam,
            hapticOverSpeedEnabled = overSpeed,
            hapticCallsEnabled = calls,
        )
        pushHapticToCore()
        return state
    }

    fun setHapticStrength(level: Int): WatchDashboardState {
        state = state.copy(
            hapticStrength = level.coerceIn(
                WatchDashboardState.MIN_HAPTIC_STRENGTH,
                WatchDashboardState.MAX_HAPTIC_STRENGTH,
            ),
        )
        pushHapticToCore()
        return state
    }

    fun updateHapticPreset(preset: HapticPreset): WatchDashboardState {
        state = when (preset) {
            HapticPreset.OFF -> state.copy(hapticPreset = preset, hapticMasterEnabled = false)
            HapticPreset.FULL -> state.copy(
                hapticPreset = preset,
                hapticMasterEnabled = true,
                hapticTurnsEnabled = true,
                hapticSpeedCamEnabled = true,
                hapticOverSpeedEnabled = true,
                hapticCallsEnabled = true,
            )
            HapticPreset.DRIVER_FOCUS -> state.copy(
                hapticPreset = preset,
                hapticMasterEnabled = true,
                hapticTurnsEnabled = true,
                hapticSpeedCamEnabled = true,
                hapticOverSpeedEnabled = false,
                hapticCallsEnabled = true,
            )
            HapticPreset.SPEED_CAM_ONLY -> state.copy(
                hapticPreset = preset,
                hapticMasterEnabled = true,
                hapticTurnsEnabled = false,
                hapticSpeedCamEnabled = true,
                hapticOverSpeedEnabled = true,
                hapticCallsEnabled = false,
            )
        }
        pushHapticToCore()
        return state
    }

    fun updateHapticCooldown(seconds: Int): WatchDashboardState {
        val clamped = seconds.coerceIn(
            WatchDashboardState.MIN_HAPTIC_COOLDOWN_S,
            WatchDashboardState.MAX_HAPTIC_COOLDOWN_S,
        )
        state = state.copy(hapticCooldownS = clamped)
        pushHapticToCore()
        return state
    }

    fun requestManualPing(isDashboardInForeground: Boolean): Boolean {
        if (!isDashboardInForeground) return false
        state = state.copy(
            foregroundPingCount = state.foregroundPingCount + 1,
            statusNoticeVi = "Đã kiểm tra kết nối đồng hồ (chỉ chạy khi mở màn hình này).",
        )
        return true
    }

    fun requestYieldBleToCompanion(): WatchDashboardState {
        state = state.copy(statusNoticeVi = "Đã nhả phiên Bluetooth tạm thời để ứng dụng đồng hồ đồng bộ.")
        return state
    }

    private fun pushHapticToCore() {
        val s = state
        core.setHapticSettings(
            HapticSettings(
                preset = s.hapticPreset,
                masterEnabled = s.hapticMasterEnabled,
                turnsEnabled = s.hapticTurnsEnabled,
                speedcamEnabled = s.hapticSpeedCamEnabled,
                overspeedEnabled = s.hapticOverSpeedEnabled,
                callsEnabled = s.hapticCallsEnabled,
                strengthLevel = s.hapticStrength.coerceIn(1, 3).toUByte(),
                cooldownS = s.hapticCooldownS.coerceIn(
                    WatchDashboardState.MIN_HAPTIC_COOLDOWN_S,
                    WatchDashboardState.MAX_HAPTIC_COOLDOWN_S,
                ).toUByte(),
            ),
        )
    }
}
