package vn.navi.features.watch

import android.content.Context
import android.os.SystemClock
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import vn.navi.adapters.huawei.HuaweiPayloadEncoding
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.WearEngineAdapter
import vn.navi.adapters.huawei.WearEngineClient
import vn.navi.adapters.xiaomi.BleV2FallbackAdapter
import vn.navi.adapters.xiaomi.BleV2GattClient
import vn.navi.adapters.xiaomi.XiaomiAuthKeyFilter
import vn.navi.adapters.xiaomi.XiaomiResult
import vn.navi.adapters.xiaomi.XmsTransportClient
import vn.navi.adapters.xiaomi.XmsWearableAdapter
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.TripSnapshot
import vn.navi.core.mock.TripState
import vn.navi.core.mock.WatchAction
import vn.navi.features.errors.ErrorCatalog

class WatchTransportCoordinator(
    private val core: NaviCoreGateway,
    private val catalog: ErrorCatalog,
    xmsClient: XmsTransportClient,
    bleV2GattClient: BleV2GattClient,
    wearEngineClient: WearEngineClient,
    huaweiEncoding: HuaweiPayloadEncoding = HuaweiPayloadEncoding.BASE64_WRAP,
    sleeper: suspend (Long) -> Unit = { delay(it) },
    private val clockMs: (() -> Long)? = null,
    autoYieldScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
) {
    private val lock = Any()
    private var yieldedTripId: UShort? = null
    private val mutableState = MutableStateFlow(WatchConnectionState())
    private val mutableWatchStopEvents = MutableSharedFlow<UShort>(extraBufferCapacity = 8)
    private val errorCapture = SyncErrorCapture { vendor, code ->
        if (state.vendor == vendor) recordError(code)
    }

    val stateFlow: StateFlow<WatchConnectionState> = mutableState.asStateFlow()
    val watchStopEvents: SharedFlow<UShort> = mutableWatchStopEvents.asSharedFlow()
    val state: WatchConnectionState get() = mutableState.value

    val xmsAdapter = XmsWearableAdapter(xmsClient, sleeper, clockMs, ::onAdapterFrameDelivered) {
        errorCapture.onAdapterError(WatchVendor.XIAOMI, it.catalogCode)
    }
    val bleV2Adapter = BleV2FallbackAdapter(
        bleV2GattClient, CoreBleV2CryptoBridge(core), sleeper, clockMs, ::onAdapterFrameDelivered,
    ) { errorCapture.onAdapterError(WatchVendor.XIAOMI, it.catalogCode) }
    val huaweiAdapter = WearEngineAdapter(
        wearEngineClient, huaweiEncoding, clockMs = clockMs, onFrameDelivered = ::onAdapterFrameDelivered,
    ) { errorCapture.onAdapterError(WatchVendor.HUAWEI, it.catalogCode) }

    private val autoYieldTimer = WatchAutoYieldTimer(autoYieldScope, bleV2Adapter, ::now, ::tryAutoYieldBleV2)

    fun selectVendor(vendor: WatchVendor, nowMs: Long = now()): WatchConnectionState {
        synchronized(lock) { yieldedTripId = null }
        autoYieldTimer.cancel()
        yieldOutgoingVendorAdapters()
        val nextTransport = if (vendor == WatchVendor.HUAWEI) ActiveWatchTransport.HUAWEI_WEAR_ENGINE else ActiveWatchTransport.XMS_OFFICIAL
        val nextModel = if (vendor == WatchVendor.XIAOMI) "Xiaomi Smart Band 9" else "Huawei Watch Fit 5"
        updateState {
            it.copy(
                vendor = vendor, transport = nextTransport, connected = false, modelName = nextModel,
                lastError = null, statusNoticeVi = "Đã chuyển kênh kết nối sang ${vendor.labelVi}.",
            )
        }
        if (vendor == WatchVendor.HUAWEI) {
            when (val res = errorCapture.captureHuawei { connectHuaweiWithReceiver() }) {
                is HuaweiResult.Success -> updateState { WatchProtocolMapper.applyHuaweiDevice(it, res.value) }
                is HuaweiResult.Failure -> recordError(res.code.catalogCode, connected = false)
            }
        }
        syncTripState(nowMs)
        return state
    }

    fun authenticateXiaomiBleV2(
        rawAuthKeyCandidates: List<String>,
        phoneNonce16: ByteArray,
        capabilityMask: UInt = XiaomiAuthKeyFilter.DEFAULT_LEAST_PRIVILEGE_CAPABILITY,
        phoneName: String = "NaviAndroid",
        nowMs: Long = now(),
    ): Boolean = when (val res = errorCapture.captureXiaomi { bleV2Adapter.connectAndAuthenticate(rawAuthKeyCandidates, phoneNonce16, capabilityMask, phoneName) }) {
        is XiaomiResult.Success -> {
            autoYieldTimer.cancel()
            if (state.vendor == WatchVendor.HUAWEI || huaweiAdapter.connectedDevice() != null || huaweiAdapter.isReceiverRegistered()) {
                huaweiAdapter.releaseConnection()
            }
            xmsAdapter.yieldToCompanion()
            synchronized(lock) { yieldedTripId = null }
            updateState {
                it.copy(
                    vendor = WatchVendor.XIAOMI, transport = ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK,
                    connected = true, modelName = if (it.vendor == WatchVendor.HUAWEI) "Xiaomi Smart Band 9 (BLE V2)" else it.modelName,
                    lastError = null, statusNoticeVi = "Đã xác thực kênh BLE V2 dự phòng cho đồng hồ Xiaomi.",
                )
            }
            syncTripState(nowMs)
            true
        }
        is XiaomiResult.Failure -> {
            val err = catalog.resolveOrFallback(res.code.catalogCode)
            updateState { it.copy(connected = if (it.vendor == WatchVendor.XIAOMI) false else it.connected, lastError = err) }
            false
        }
    }

    fun syncTripState(nowMs: Long = now()) {
        val snap = core.getTripSnapshot()
        val expectedDetached = if (snap.state == TripState.NAVIGATING) snap.watchDetached else false
        if (state.watchDetached != expectedDetached) updateState { it.copy(watchDetached = expectedDetached) }
        if (snap.state != TripState.NAVIGATING) {
            synchronized(lock) { yieldedTripId = null }
            deactivateAdapters(nowMs)
            autoYieldTimer.scheduleIfNeeded()
            return
        }
        if (isManuallyYieldedFor(snap)) {
            deactivateAdapters(nowMs)
            autoYieldTimer.scheduleIfNeeded()
            return
        }
        synchronized(lock) { if (yieldedTripId != snap.tripId) yieldedTripId = null }
        autoYieldTimer.cancel()
        when (state.transport) {
            ActiveWatchTransport.XMS_OFFICIAL -> xmsAdapter.setSessionActive(true)
            ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK -> bleV2Adapter.setSessionActive(true)
            ActiveWatchTransport.HUAWEI_WEAR_ENGINE -> huaweiAdapter.setSessionActive(true)
        }
    }

    fun pumpTxOnce(nowMs: Long = now()): Boolean {
        val snap = core.getTripSnapshot()
        if (snap.state != TripState.NAVIGATING) {
            synchronized(lock) { yieldedTripId = null }
            xmsAdapter.setSessionActive(false); huaweiAdapter.setSessionActive(false); bleV2Adapter.setSessionActive(false)
            if (!tryAutoYieldBleV2(nowMs) && bleV2Adapter.isConnected()) autoYieldTimer.scheduleIfNeeded()
            return false
        }
        if (isManuallyYieldedFor(snap)) {
            deactivateAdapters(nowMs)
            autoYieldTimer.scheduleIfNeeded()
            return false
        }
        val transport = state.transport
        if (!prepareActiveTransportForTick(transport, nowMs)) return false
        val packet = core.pollNextTxFrame(nowMs.coerceAtLeast(0L).toULong()) ?: return false
        return WatchProtocolMapper.dispatchPacket(
            transport = transport, packet = packet, nowMs = nowMs,
            xmsAdapter = xmsAdapter, bleV2Adapter = bleV2Adapter, huaweiAdapter = huaweiAdapter,
            runSyncXiaomi = errorCapture::captureXiaomi, runSyncHuawei = errorCapture::captureHuawei,
            updateState = ::updateState, recordError = { recordError(it) },
        )
    }

    fun onBleV2EncryptedBytesReceived(ciphertext: ByteArray, nowMs: Long = now()): WatchAction? =
        when (val plain = errorCapture.captureXiaomi { bleV2Adapter.onEncryptedBytesReceived(ciphertext) }) {
            is XiaomiResult.Success -> onWatchBytesReceived(plain.value, nowMs)
            is XiaomiResult.Failure -> { recordError(plain.code.catalogCode); null }
        }

    fun onWatchBytesReceived(rawFrame: ByteArray, nowMs: Long = now()): WatchAction? =
        WatchProtocolMapper.processInboundWatchBytes(
            rawFrame = rawFrame, core = core, catalog = catalog,
            onStopNav = { stoppedTripId -> syncTripState(nowMs); mutableWatchStopEvents.tryEmit(stoppedTripId) },
            updateState = ::updateState,
        )

    fun checkConnectionForeground(isDashboardInForeground: Boolean, nowMs: Long = now()): Boolean {
        if (!isDashboardInForeground) return false
        val onConnected = { synchronized(lock) { yieldedTripId = null }; syncTripState(nowMs) }
        return when (state.transport) {
            ActiveWatchTransport.XMS_OFFICIAL -> executeXiaomiForegroundPing(
                errorCapture.captureXiaomi { xmsAdapter.pingForeground(true) }, onConnected, ::updateState, ::recordError,
            )
            ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK -> executeXiaomiForegroundPing(
                errorCapture.captureXiaomi { bleV2Adapter.pingForeground(true) }, onConnected, ::updateState, ::recordError,
            )
            ActiveWatchTransport.HUAWEI_WEAR_ENGINE -> executeHuaweiForegroundPing(
                huaweiAdapter, errorCapture, ::connectHuaweiWithReceiver, onConnected, ::updateState, ::recordError,
            )
        }
    }

    fun yieldConnectionToCompanionApp(nowMs: Long = now()): WatchConnectionState {
        val snap = core.getTripSnapshot()
        synchronized(lock) { yieldedTripId = if (snap.state == TripState.NAVIGATING && snap.tripId != 0.toUShort()) snap.tripId else null }
        autoYieldTimer.cancel()
        yieldOutgoingVendorAdapters()
        return updateState {
            it.copy(connected = false, lastError = null, yieldCount = it.yieldCount + 1, statusNoticeVi = "Đã trả phiên kết nối để ứng dụng đồng hồ đồng bộ.")
        }
    }

    fun clearStuckSession(nowMs: Long = now()): WatchConnectionState {
        synchronized(lock) { yieldedTripId = null }
        val isHuawei = state.transport == ActiveWatchTransport.HUAWEI_WEAR_ENGINE
        if (isHuawei) huaweiAdapter.clearSession() else { autoYieldTimer.cancel(); yieldOutgoingVendorAdapters() }
        syncTripState(nowMs)
        return updateState { it.copy(connected = if (isHuawei) it.connected else false, lastError = null, statusNoticeVi = "Đã dọn phiên kết nối đồng hồ.") }
    }

    private fun prepareActiveTransportForTick(transport: ActiveWatchTransport, nowMs: Long): Boolean {
        return when (transport) {
            ActiveWatchTransport.XMS_OFFICIAL -> { xmsAdapter.setSessionActive(true); xmsAdapter.tick(nowMs); true }
            ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK -> {
                val wasConnected = bleV2Adapter.isConnected()
                bleV2Adapter.setSessionActive(true); bleV2Adapter.tick(nowMs)
                !(wasConnected && !bleV2Adapter.isConnected())
            }
            ActiveWatchTransport.HUAWEI_WEAR_ENGINE -> prepareHuaweiTransportForTick(
                huaweiAdapter, errorCapture, nowMs, ::connectHuaweiWithReceiver, ::updateState, ::recordError,
            )
        }
    }

    private fun connectHuaweiWithReceiver() = huaweiAdapter.connect { bytes -> onWatchBytesReceived(bytes, now()) }

    private fun tryAutoYieldBleV2(nowMs: Long): Boolean {
        if (!bleV2Adapter.checkAutoYieldIdle(nowMs)) return false
        autoYieldTimer.cancel()
        updateState {
            it.copy(
                connected = if (it.transport == ActiveWatchTransport.XIAOMI_BLE_V2_FALLBACK) false else it.connected,
                yieldCount = it.yieldCount + 1,
                statusNoticeVi = "Đã tự động nhả phiên BLE sau 30 giây nhàn rỗi cho Mi Fitness.",
            )
        }
        return true
    }

    private fun onAdapterFrameDelivered(seq: UByte, ackNowMs: Long) {
        core.ackTxFrame(seq, ackNowMs.coerceAtLeast(0L).toULong())
        updateState { it.copy(txAckedCount = it.txAckedCount + 1, lastError = null) }
    }

    private fun deactivateAdapters(nowMs: Long) {
        xmsAdapter.setSessionActive(false); huaweiAdapter.setSessionActive(false)
        if (bleV2Adapter.isConnected()) bleV2Adapter.markTripIdle(nowMs) else bleV2Adapter.setSessionActive(false)
    }

    private fun yieldOutgoingVendorAdapters() = when (state.vendor) {
        WatchVendor.XIAOMI -> { xmsAdapter.yieldToCompanion(); bleV2Adapter.yieldToCompanionNow() }
        WatchVendor.HUAWEI -> huaweiAdapter.releaseConnection()
    }

    private fun isManuallyYieldedFor(snap: TripSnapshot): Boolean = synchronized(lock) {
        yieldedTripId != null && snap.state == TripState.NAVIGATING && snap.tripId == yieldedTripId
    }

    private fun recordError(code: String, connected: Boolean? = null): WatchConnectionState {
        val nextConnected = connected ?: if (code in DISCONNECT_ERROR_CODES) false else null
        return updateState { it.copy(connected = nextConnected ?: it.connected, lastError = catalog.resolveOrFallback(code)) }
    }

    private fun now(): Long = clockMs?.invoke() ?: WatchMonotonicClock.jvmFallbackMs()
    private fun updateState(transform: (WatchConnectionState) -> WatchConnectionState): WatchConnectionState =
        synchronized(lock) { transform(mutableState.value).also { mutableState.value = it } }

    companion object {
        private val DISCONNECT_ERROR_CODES: Set<String> = setOf("BLE_LINK_LOST", "BLE_SESSION_HELD_BY_COMPANION", "OEM_ASSOCIATED_LAUNCH_DENIED")
        fun createDefault(context: Context, core: NaviCoreGateway, catalog: ErrorCatalog) = WatchTransportCoordinator(
            core, catalog, AndroidXmsTransportClient(context), AndroidBleV2GattClient(), AndroidWearEngineClient(context),
            clockMs = { SystemClock.elapsedRealtime() },
        )
    }
}
