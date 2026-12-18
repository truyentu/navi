package vn.navi.adapters.huawei

enum class HuaweiErrorCode(val catalogCode: String) {
    HUAWEI_WE_ERROR("HUAWEI_WE_ERROR"),
    HUAWEI_UPDATING_STUCK("HUAWEI_UPDATING_STUCK"),
    BLE_QUEUE_FULL("BLE_QUEUE_FULL"),
    BLE_LINK_LOST("BLE_LINK_LOST"),
    INVALID_UWP_FRAME("INVALID_UWP_FRAME"),
    WATCH_MAP_RENDER_ERROR("WATCH_MAP_RENDER_ERROR"),
    OEM_ASSOCIATED_LAUNCH_DENIED("OEM_ASSOCIATED_LAUNCH_DENIED"),
}

enum class HuaweiTxPriority {
    P0_CRITICAL,
    P1_LATEST_TELEMETRY,
    P2_PREEMPTIBLE_MAP,
}

enum class HuaweiPayloadEncoding {
    BASE64_WRAP,
    RAW_BINARY,
}

data class HuaweiTxFrame(
    val seq: UByte,
    val priority: HuaweiTxPriority,
    val payload: ByteArray,
) {
    override fun equals(other: Any?): Boolean =
        other is HuaweiTxFrame &&
            seq == other.seq &&
            priority == other.priority &&
            payload.contentEquals(other.payload)

    override fun hashCode(): Int =
        (seq.hashCode() * 31 + priority.hashCode()) * 31 + payload.contentHashCode()
}

sealed class HuaweiResult<out T> {
    data class Success<T>(val value: T) : HuaweiResult<T>()
    data class Failure(val code: HuaweiErrorCode, val detail: String = "") : HuaweiResult<Nothing>()
}

data class HuaweiWatchDevice(
    val deviceId: String,
    val modelName: String,
    val batteryPct: Int = 100,
    val watchAppInstalled: Boolean = true,
    val isUpdatingScreen: Boolean = false,
)

data class HuaweiSendOutcome(
    val dispatched: Boolean,
    val queued: Boolean,
    val droppedDueToIdle: Boolean,
    val forceUnlocked: Boolean,
)

data class InFlightDispatch(
    val token: Long,
    val frame: HuaweiTxFrame,
)

data class ForceUnlockEvent(
    val unlocked: Boolean,
    val updatingStuckDetected: Boolean,
)

interface WearEngineClient {
    fun isCompanionInstalled(): Boolean
    fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice>
    fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit>
    fun unregisterReceiver()
    fun sendP2pMessage(
        wirePayload: ByteArray,
        onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
    ): HuaweiResult<Unit>

    fun pingWatch(): HuaweiResult<HuaweiWatchDevice>
    fun release()
}
