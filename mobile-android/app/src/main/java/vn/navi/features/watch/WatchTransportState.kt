package vn.navi.features.watch

import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.HuaweiTxFrame
import vn.navi.adapters.huawei.HuaweiTxPriority
import vn.navi.adapters.huawei.HuaweiWatchDevice
import vn.navi.adapters.huawei.WearEngineAdapter
import vn.navi.adapters.xiaomi.BleV2FallbackAdapter
import vn.navi.adapters.xiaomi.WatchPreFlightInfo
import vn.navi.adapters.xiaomi.XiaomiErrorCode
import vn.navi.adapters.xiaomi.XiaomiResult
import vn.navi.adapters.xiaomi.XiaomiTxFrame
import vn.navi.adapters.xiaomi.XiaomiTxPriority
import vn.navi.adapters.xiaomi.XmsWearableAdapter
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.NaviError
import vn.navi.core.mock.TripSnapshot
import vn.navi.core.mock.TripState
import vn.navi.core.mock.TxPacket
import vn.navi.core.mock.TxPriority
import vn.navi.core.mock.UwpFrame
import vn.navi.core.mock.WatchAction
import vn.navi.features.errors.ErrorCatalog
import vn.navi.features.errors.LocalizedError

enum class WatchVendor(val labelVi: String) {
    XIAOMI("Xiaomi (XMS / BLE V2)"),
    HUAWEI("Huawei (WearEngine)"),
}

enum class ActiveWatchTransport(val labelVi: String) {
    XMS_OFFICIAL("Xiaomi XMS"),
    XIAOMI_BLE_V2_FALLBACK("Xiaomi BLE V2"),
    HUAWEI_WEAR_ENGINE("Huawei WearEngine"),
}

data class WatchConnectionState(
    val vendor: WatchVendor = WatchVendor.XIAOMI,
    val transport: ActiveWatchTransport = ActiveWatchTransport.XMS_OFFICIAL,
    val connected: Boolean = false,
    val modelName: String = "Xiaomi Smart Band 9",
    val watchBatteryPct: Int = 84,
    val freeStorageMb: Int = 18,
    val watchAppVersion: String = "1.0.0",
    val watchDetached: Boolean = false,
    val lastError: LocalizedError? = null,
    val statusNoticeVi: String? = null,
    val txAckedCount: Int = 0,
    val staleTripIdDrops: Int = 0,
    val yieldCount: Int = 0,
)

internal object WatchProtocolMapper {
    const val EVENT_STOP_NAV: Int = 8
    const val EVENT_WATCH_DETACHED: Int = 9
    const val EVENT_RESYNC_TRIP: Int = 10
    const val EVENT_MAP_RENDER_ERROR: Int = 19
    private const val MIN_EVENT_TYPE: Int = 1
    private const val MAX_EVENT_TYPE: Int = 19
    private const val MAX_BATTERY_PCT: Int = 100
    private val TRIP_SCOPED_EVENTS: Set<Int> = setOf(2, 3, 4, 5, 6, 8, 9, 10, 16, 19)

    fun isValidWatchEvent(decoded: UwpFrame): Boolean {
        if (decoded.msgType != 5.toUByte()) return true
        if (decoded.payload.size != 9) return false
        val eventType = decoded.payload[2].toUByte().toInt()
        val batPct = decoded.payload[7].toUByte().toInt()
        return eventType in MIN_EVENT_TYPE..MAX_EVENT_TYPE && batPct in 0..MAX_BATTERY_PCT
    }

    fun isStaleTripEvent(decoded: UwpFrame, before: TripSnapshot): Boolean {
        if (decoded.msgType != 5.toUByte() || decoded.payload.size != 9) return false
        val frameTripId = ((decoded.payload[0].toInt() and 0xFF) or ((decoded.payload[1].toInt() and 0xFF) shl 8)).toUShort()
        val eventType = decoded.payload[2].toUByte().toInt()
        if (eventType !in TRIP_SCOPED_EVENTS) return false
        return before.state != TripState.NAVIGATING || before.tripId == 0.toUShort() || frameTripId != before.tripId
    }

    fun mapXiaomiPriority(priority: TxPriority): XiaomiTxPriority = when (priority) {
        TxPriority.P0_CRITICAL -> XiaomiTxPriority.P0_CRITICAL
        TxPriority.P1_LATEST_TELEMETRY -> XiaomiTxPriority.P1_LATEST_TELEMETRY
        TxPriority.P2_PREEMPTIBLE_MAP -> XiaomiTxPriority.P2_PREEMPTIBLE_MAP
    }

    fun mapHuaweiPriority(priority: TxPriority): HuaweiTxPriority = when (priority) {
        TxPriority.P0_CRITICAL -> HuaweiTxPriority.P0_CRITICAL
        TxPriority.P1_LATEST_TELEMETRY -> HuaweiTxPriority.P1_LATEST_TELEMETRY
        TxPriority.P2_PREEMPTIBLE_MAP -> HuaweiTxPriority.P2_PREEMPTIBLE_MAP
    }

    fun applyValidAction(
        state: WatchConnectionState,
        eventType: Int,
        batPct: Int,
        renderError: LocalizedError,
    ): WatchConnectionState = when (eventType) {
        EVENT_STOP_NAV -> state.copy(watchBatteryPct = batPct, watchDetached = false)
        EVENT_WATCH_DETACHED -> state.copy(watchBatteryPct = batPct, watchDetached = true)
        EVENT_RESYNC_TRIP -> state.copy(watchBatteryPct = batPct, watchDetached = false)
        EVENT_MAP_RENDER_ERROR -> state.copy(watchBatteryPct = batPct, lastError = renderError)
        else -> state.copy(watchBatteryPct = batPct)
    }

    fun applyHuaweiDevice(
        state: WatchConnectionState,
        device: HuaweiWatchDevice?,
        noticeVi: String? = state.statusNoticeVi,
    ): WatchConnectionState = state.copy(
        connected = device != null,
        modelName = device?.modelName ?: state.modelName,
        watchBatteryPct = device?.batteryPct ?: state.watchBatteryPct,
        lastError = null,
        statusNoticeVi = noticeVi,
    )

    fun applyXiaomiInfo(
        state: WatchConnectionState,
        info: WatchPreFlightInfo?,
        noticeVi: String,
    ): WatchConnectionState {
        val version = info?.installedApps?.get("vn.navi.vela")
            ?: info?.installedApps?.values?.firstOrNull()
            ?: state.watchAppVersion
        return state.copy(
            connected = info != null,
            modelName = info?.modelName ?: state.modelName,
            watchBatteryPct = info?.batteryPct ?: state.watchBatteryPct,
            freeStorageMb = info?.freeStorageMb ?: state.freeStorageMb,
            watchAppVersion = version,
            lastError = null,
            statusNoticeVi = noticeVi,
        )
    }

    fun processInboundWatchBytes(
        rawFrame: ByteArray,
        core: NaviCoreGateway,
        catalog: ErrorCatalog,
        onStopNav: (UShort) -> Unit,
        updateState: ((WatchConnectionState) -> WatchConnectionState) -> WatchConnectionState,
    ): WatchAction? {
        val decoded = try { core.decodeUwpFrame(rawFrame) } catch (err: NaviError) {
            updateState { it.copy(lastError = catalog.fromNaviError(err)) }
            return null
        }
        if (!isValidWatchEvent(decoded)) {
            updateState { it.copy(lastError = catalog.resolveOrFallback("INVALID_UWP_FRAME")) }
            return null
        }
        if (isStaleTripEvent(decoded, core.getTripSnapshot())) {
            updateState { it.copy(staleTripIdDrops = it.staleTripIdDrops + 1) }
            return null
        }
        val action = try { core.handleWatchBytes(rawFrame) } catch (err: NaviError) {
            updateState { it.copy(lastError = catalog.fromNaviError(err)) }
            return null
        } ?: return null

        val ev = action.eventType.toInt()
        if (ev == EVENT_STOP_NAV) {
            if (!core.stopTripIfMatches(action.tripId)) {
                updateState { it.copy(staleTripIdDrops = it.staleTripIdDrops + 1) }
                return null
            }
            onStopNav(action.tripId)
        }
        val renderErr = catalog.resolveOrFallback("WATCH_MAP_RENDER_ERROR")
        updateState { applyValidAction(it, ev, action.watchBatPct.toInt(), renderErr) }
        return action
    }

    fun dispatchPacket(
        transport: ActiveWatchTransport,
        packet: TxPacket,
        nowMs: Long,
        xmsAdapter: XmsWearableAdapter,
        bleV2Adapter: BleV2FallbackAdapter,
        huaweiAdapter: WearEngineAdapter,
        runSyncXiaomi: (() -> XiaomiResult<vn.navi.adapters.xiaomi.XiaomiSendOutcome>) -> XiaomiResult<vn.navi.adapters.xiaomi.XiaomiSendOutcome>,
        runSyncHuawei: (() -> HuaweiResult<vn.navi.adapters.huawei.HuaweiSendOutcome>) -> HuaweiResult<vn.navi.adapters.huawei.HuaweiSendOutcome>,
        updateState: ((WatchConnectionState) -> WatchConnectionState) -> WatchConnectionState,
        recordError: (String) -> Unit,
    ): Boolean = when (transport) {
        ActiveWatchTransport.XMS_OFFICIAL -> {
            val frame = XiaomiTxFrame(packet.seq, mapXiaomiPriority(packet.priority), packet.wireBytes)
            when (val res = runSyncXiaomi { xmsAdapter.sendFrame(frame, nowMs) }) {
                is XiaomiResult.Success -> res.value.dispatched || res.value.queued
                is XiaomiResult.Failure -> {
                    val canFallback = (res.code == XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED ||
                        res.code == XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION) && bleV2Adapter.isConnected()
                    if (canFallback) {
                        xmsAdapter.setSessionActive(false)
                        var switched = false
                        updateState {
                            if (it.vendor != WatchVendor.XIAOMI) {
                                it
                            } else {
                                switched = true
                                it.copy(
                                    transport = ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK,
                                    connected = true,
                                    lastError = null,
                                    statusNoticeVi = "Đã tự chuyển sang kênh BLE V2 dự phòng cho đồng hồ Xiaomi.",
                                )
                            }
                        }
                        if (!switched) {
                            false
                        } else {
                            bleV2Adapter.setSessionActive(true)
                            sendBleV2(bleV2Adapter, frame, nowMs, runSyncXiaomi, recordError)
                        }
                    } else {
                        recordError(res.code.catalogCode)
                        false
                    }
                }
            }
        }
        ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK -> sendBleV2(
            bleV2Adapter,
            XiaomiTxFrame(packet.seq, mapXiaomiPriority(packet.priority), packet.wireBytes),
            nowMs,
            runSyncXiaomi,
            recordError,
        )
        ActiveWatchTransport.HUAWEI_WEAR_ENGINE -> {
            val frame = HuaweiTxFrame(packet.seq, mapHuaweiPriority(packet.priority), packet.wireBytes)
            when (val res = runSyncHuawei { huaweiAdapter.sendFrame(frame, nowMs) }) {
                is HuaweiResult.Success -> res.value.dispatched || res.value.queued
                is HuaweiResult.Failure -> { recordError(res.code.catalogCode); false }
            }
        }
    }

    private fun sendBleV2(
        bleV2Adapter: BleV2FallbackAdapter,
        frame: XiaomiTxFrame,
        nowMs: Long,
        runSyncXiaomi: (() -> XiaomiResult<vn.navi.adapters.xiaomi.XiaomiSendOutcome>) -> XiaomiResult<vn.navi.adapters.xiaomi.XiaomiSendOutcome>,
        recordError: (String) -> Unit,
    ): Boolean = when (val res = runSyncXiaomi { bleV2Adapter.sendFrame(frame, nowMs) }) {
        is XiaomiResult.Success -> res.value.dispatched || res.value.queued
        is XiaomiResult.Failure -> { recordError(res.code.catalogCode); false }
    }
}
