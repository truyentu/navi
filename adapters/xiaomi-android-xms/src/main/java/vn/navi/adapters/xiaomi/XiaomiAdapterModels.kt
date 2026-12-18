package vn.navi.adapters.xiaomi

enum class XiaomiErrorCode(val catalogCode: String) {
    BLE_AUTH_KEY_REJECTED("BLE_AUTH_KEY_REJECTED"),
    BLE_AUTH_KEY_MASKED("BLE_AUTH_KEY_MASKED"),
    BLE_SESSION_HELD_BY_COMPANION("BLE_SESSION_HELD_BY_COMPANION"),
    BLE_QUEUE_FULL("BLE_QUEUE_FULL"),
    BLE_INSTALL_PREPARE_TIMEOUT("BLE_INSTALL_PREPARE_TIMEOUT"),
    BLE_LINK_LOST("BLE_LINK_LOST"),
    INVALID_BLE_INPUT("INVALID_BLE_INPUT"),
    WATCH_STORAGE_LOW("WATCH_STORAGE_LOW"),
    WATCH_BATTERY_LOW("WATCH_BATTERY_LOW"),
    WATCH_APP_OUTDATED("WATCH_APP_OUTDATED"),
    WATCH_UNINSTALL_FAILED("WATCH_UNINSTALL_FAILED"),
    OEM_ASSOCIATED_LAUNCH_DENIED("OEM_ASSOCIATED_LAUNCH_DENIED"),
}

enum class XiaomiTxPriority {
    P0_CRITICAL,
    P1_LATEST_TELEMETRY,
    P2_PREEMPTIBLE_MAP,
}

data class XiaomiTxFrame(
    val seq: UByte,
    val priority: XiaomiTxPriority,
    val payload: ByteArray,
) {
    override fun equals(other: Any?): Boolean =
        other is XiaomiTxFrame &&
            seq == other.seq &&
            priority == other.priority &&
            payload.contentEquals(other.payload)

    override fun hashCode(): Int =
        (seq.hashCode() * 31 + priority.hashCode()) * 31 + payload.contentHashCode()
}

sealed class XiaomiResult<out T> {
    data class Success<T>(val value: T) : XiaomiResult<T>()
    data class Failure(val code: XiaomiErrorCode, val detail: String = "") : XiaomiResult<Nothing>()
}

data class WatchPreFlightInfo(
    val modelName: String,
    val freeStorageMb: Int,
    val batteryPct: Int,
    val installedApps: Map<String, String> = emptyMap(),
)

data class OfflineRpkPackage(
    val appId: String,
    val version: String,
    val bytes: ByteArray,
    val expectedSha256Hex: String? = null,
) {
    override fun equals(other: Any?): Boolean =
        other is OfflineRpkPackage &&
            appId == other.appId &&
            version == other.version &&
            expectedSha256Hex == other.expectedSha256Hex &&
            bytes.contentEquals(other.bytes)

    override fun hashCode(): Int =
        ((appId.hashCode() * 31 + version.hashCode()) * 31 + (expectedSha256Hex?.hashCode() ?: 0)) * 31 +
            bytes.contentHashCode()
}

data class XiaomiSendOutcome(
    val dispatched: Boolean,
    val queued: Boolean,
    val droppedDueToIdle: Boolean,
    val forceUnlocked: Boolean,
)

data class BleV2Step2Challenge(
    val watchNonce16: ByteArray,
    val watchHmac32: ByteArray,
) {
    override fun equals(other: Any?): Boolean =
        other is BleV2Step2Challenge &&
            watchNonce16.contentEquals(other.watchNonce16) &&
            watchHmac32.contentEquals(other.watchHmac32)

    override fun hashCode(): Int = watchNonce16.contentHashCode() * 31 + watchHmac32.contentHashCode()
}

data class BleV2Step2Match(
    val matched: Boolean,
    val matchedCandidateIndex: Int?,
)

interface BleV2CryptoBridge {
    fun startAuth(phoneNonce16: ByteArray): ByteArray
    fun verifyStep2Candidates(
        phoneNonce16: ByteArray,
        watchNonce16: ByteArray,
        watchHmac32: ByteArray,
        candidateKeys: List<ByteArray>,
    ): BleV2Step2Match

    fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray
    fun encryptFrame(plaintext: ByteArray): ByteArray
    fun decryptFrame(ciphertext: ByteArray): ByteArray
    fun shouldYieldIdle(nowMs: ULong): Boolean
}

interface XmsTransportClient {
    fun installedCompanionPackages(): Set<String>
    fun getInstalledList(): XiaomiResult<WatchPreFlightInfo>
    fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit>
    fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit>
    fun uninstallApp(appId: String): XiaomiResult<Unit>
    fun sendMessage(
        frame: XiaomiTxFrame,
        onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
    ): XiaomiResult<Unit>

    fun ping(): XiaomiResult<WatchPreFlightInfo>
    fun releaseSession()
}

interface BleV2GattClient {
    fun connect(): XiaomiResult<Unit>
    fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge>
    fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit>
    fun writeEncryptedFrame(
        seq: UByte,
        ciphertext: ByteArray,
        onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
    ): XiaomiResult<Unit>

    fun getInstalledList(): XiaomiResult<WatchPreFlightInfo>
    fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit>
    fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit>
    fun uninstallApp(appId: String): XiaomiResult<Unit>
    fun ping(): XiaomiResult<WatchPreFlightInfo>
    fun disconnectAndYield()
}
