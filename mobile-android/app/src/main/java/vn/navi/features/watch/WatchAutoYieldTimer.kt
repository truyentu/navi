package vn.navi.features.watch

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.xiaomi.BleV2FallbackAdapter
import vn.navi.adapters.xiaomi.XiaomiResult

internal class WatchAutoYieldTimer(
    private val scope: CoroutineScope,
    private val bleV2Adapter: BleV2FallbackAdapter,
    private val nowProvider: () -> Long,
    private val onYieldCheck: (Long) -> Boolean,
) {
    private val lock = Any()
    private var pendingJob: Job? = null

    fun scheduleIfNeeded() {
        synchronized(lock) {
            if (!bleV2Adapter.isConnected() || bleV2Adapter.isSessionActive()) {
                pendingJob?.cancel()
                pendingJob = null
                return
            }
            if (pendingJob?.isActive == true) return
            pendingJob = scope.launch {
                while (bleV2Adapter.isConnected() && !bleV2Adapter.isSessionActive()) {
                    val waitMs = bleV2Adapter.remainingIdleYieldMs(nowProvider())
                    if (waitMs > 0L) delay(waitMs)
                    val ts = nowProvider()
                    if (onYieldCheck(ts)) return@launch
                    if (waitMs <= 0L) return@launch
                }
            }
        }
    }

    fun cancel() {
        synchronized(lock) {
            pendingJob?.cancel()
            pendingJob = null
        }
    }
}

internal class SyncErrorCapture(
    private val emitError: (WatchVendor, String) -> Unit,
) {
    private val buffer = ThreadLocal<MutableList<Pair<WatchVendor, String>>?>()

    fun onAdapterError(vendor: WatchVendor, code: String) {
        val current = buffer.get()
        if (current != null) current += (vendor to code) else emitError(vendor, code)
    }

    fun <T> captureXiaomi(block: () -> XiaomiResult<T>): XiaomiResult<T> =
        runCapture({ it is XiaomiResult.Failure }, block)

    fun <T> captureHuawei(block: () -> HuaweiResult<T>): HuaweiResult<T> =
        runCapture({ it is HuaweiResult.Failure }, block)

    private inline fun <T> runCapture(discardOnResult: (T) -> Boolean, block: () -> T): T {
        val prev = buffer.get()
        val collected = mutableListOf<Pair<WatchVendor, String>>()
        buffer.set(collected)
        val result = try { block() } finally { buffer.set(prev) }
        if (!discardOnResult(result)) collected.forEach { (vendor, code) -> emitError(vendor, code) }
        return result
    }
}

internal object WatchMonotonicClock {
    private val originNs: Long = System.nanoTime()

    fun jvmFallbackMs(): Long =
        ((System.nanoTime() - originNs).coerceAtLeast(0L) / 1_000_000L) + 1_000L
}

internal fun executeXiaomiForegroundPing(
    res: XiaomiResult<vn.navi.adapters.xiaomi.WatchPreFlightInfo?>,
    onConnected: () -> Unit,
    updateState: ((WatchConnectionState) -> WatchConnectionState) -> WatchConnectionState,
    recordError: (String, Boolean?) -> WatchConnectionState,
): Boolean = when (res) {
    is XiaomiResult.Success -> {
        val info = res.value
        if (info != null) onConnected()
        updateState { WatchProtocolMapper.applyXiaomiInfo(it, info, "Kết nối đồng hồ Xiaomi ổn định (chỉ kiểm tra ở màn hình chính).") }
        info != null
    }
    is XiaomiResult.Failure -> { recordError(res.code.catalogCode, false); false }
}

internal fun executeHuaweiForegroundPing(
    huaweiAdapter: vn.navi.adapters.huawei.WearEngineAdapter,
    errorCapture: SyncErrorCapture,
    connectWithReceiver: () -> HuaweiResult<vn.navi.adapters.huawei.HuaweiWatchDevice>,
    onConnected: () -> Unit,
    updateState: ((WatchConnectionState) -> WatchConnectionState) -> WatchConnectionState,
    recordError: (String, Boolean?) -> WatchConnectionState,
): Boolean {
    val res = errorCapture.captureHuawei {
        if (huaweiAdapter.connectedDevice() == null || !huaweiAdapter.isReceiverRegistered()) {
            when (val conn = connectWithReceiver()) {
                is HuaweiResult.Success -> huaweiAdapter.pingForeground(true)
                is HuaweiResult.Failure -> conn
            }
        } else {
            huaweiAdapter.pingForeground(true)
        }
    }
    return when (res) {
        is HuaweiResult.Success -> {
            val dev = res.value
            if (dev != null) onConnected()
            updateState { WatchProtocolMapper.applyHuaweiDevice(it, dev, "Kết nối Huawei WearEngine ổn định (chỉ kiểm tra ở màn hình chính).") }
            dev != null
        }
        is HuaweiResult.Failure -> { recordError(res.code.catalogCode, false); false }
    }
}

internal fun prepareHuaweiTransportForTick(
    huaweiAdapter: vn.navi.adapters.huawei.WearEngineAdapter,
    errorCapture: SyncErrorCapture,
    nowMs: Long,
    connectWithReceiver: () -> HuaweiResult<vn.navi.adapters.huawei.HuaweiWatchDevice>,
    updateState: ((WatchConnectionState) -> WatchConnectionState) -> WatchConnectionState,
    recordError: (String, Boolean?) -> WatchConnectionState,
): Boolean {
    huaweiAdapter.setSessionActive(true)
    if (huaweiAdapter.connectedDevice() == null || !huaweiAdapter.isReceiverRegistered()) {
        when (val conn = errorCapture.captureHuawei { connectWithReceiver() }) {
            is HuaweiResult.Success -> updateState { WatchProtocolMapper.applyHuaweiDevice(it, conn.value) }
            is HuaweiResult.Failure -> { recordError(conn.code.catalogCode, false); return false }
        }
    }
    val tickRes = errorCapture.captureHuawei { huaweiAdapter.tick(nowMs) }
    return if (tickRes is HuaweiResult.Failure) { recordError(tickRes.code.catalogCode, null); false } else true
}

