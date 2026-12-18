package vn.navi.adapters.xiaomi

import kotlinx.coroutines.delay

class XmsWearableAdapter(
    private val client: XmsTransportClient,
    private val sleeper: suspend (Long) -> Unit = { delay(it) },
    private val clockMs: (() -> Long)? = null,
    private val onFrameDelivered: ((seq: UByte, nowMs: Long) -> Unit)? = null,
    private val onTransportError: ((XiaomiErrorCode) -> Unit)? = null,
) {
    private val lock = Any()
    private val scheduler = XiaomiTxScheduler(FORCE_UNLOCK_MS, MAX_P0_QUEUE_SIZE)
    private var sessionActive: Boolean = false
    private var lastObservedNowMs: Long = 0L
    private var lastError: XiaomiErrorCode? = null

    fun hasSupportedCompanion(): Boolean =
        client.installedCompanionPackages().any { it in COMPANION_PACKAGES }

    fun setSessionActive(active: Boolean) {
        synchronized(lock) { sessionActive = active }
        if (!active) scheduler.clearPendingOnly()
    }

    fun isSessionActive(): Boolean = synchronized(lock) { sessionActive }
    fun isTransferring(): Boolean = scheduler.isTransferring()
    fun forceUnlockCount(): Int = scheduler.forceUnlockCount()
    fun lastErrorCode(): XiaomiErrorCode? = synchronized(lock) { lastError }

    fun runPreFlightCheck(
        appId: String,
        minRequiredVersion: String,
        requireInstalled: Boolean = false,
    ): XiaomiResult<WatchPreFlightInfo> {
        if (!hasSupportedCompanion()) {
            return recordFailure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, "COMPANION_NOT_FOUND")
        }
        val info = when (val listed = client.getInstalledList()) {
            is XiaomiResult.Success -> listed.value
            is XiaomiResult.Failure -> return recordFailure(listed.code, listed.detail)
        }
        return when (val valid = XiaomiTxScheduler.validatePreFlightResources(info, appId, minRequiredVersion, requireInstalled)) {
            is XiaomiResult.Success -> valid
            is XiaomiResult.Failure -> recordFailure(valid.code, valid.detail)
        }
    }

    suspend fun installOfflineRpk(pkg: OfflineRpkPackage): XiaomiResult<WatchPreFlightInfo> {
        val verified = XiaomiAuthKeyFilter.verifyOfflineRpkPackage(pkg)
        if (verified is XiaomiResult.Failure) return recordFailure(verified.code, verified.detail)

        val preFlight = runPreFlightCheck(pkg.appId, minRequiredVersion = "0.0.0", requireInstalled = false)
        val info = when (preFlight) {
            is XiaomiResult.Success -> preFlight.value
            is XiaomiResult.Failure -> return preFlight
        }
        val prepared = XiaomiTxScheduler.prepareInstallWithBackoff(sleeper) {
            client.prepareInstallApp(pkg.appId, pkg.bytes.size)
        }
        if (prepared is XiaomiResult.Failure) return recordFailure(prepared.code, prepared.detail)

        return when (val pushed = client.pushOfflineRpkBytes(pkg.appId, pkg.bytes)) {
            is XiaomiResult.Success -> XiaomiResult.Success(info)
            is XiaomiResult.Failure -> recordFailure(pushed.code, pushed.detail)
        }
    }

    fun uninstallOfflineRpk(appId: String): XiaomiResult<Unit> {
        if (appId.isBlank()) return recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "BLANK_APP_ID")
        return when (val res = client.uninstallApp(appId)) {
            is XiaomiResult.Success -> res
            is XiaomiResult.Failure -> {
                val mapped = when (res.code) {
                    XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION,
                    XiaomiErrorCode.BLE_LINK_LOST,
                    -> res.code
                    else -> XiaomiErrorCode.WATCH_UNINSTALL_FAILED
                }
                recordFailure(mapped, res.detail)
            }
        }
    }

    fun sendFrame(frame: XiaomiTxFrame, nowMs: Long): XiaomiResult<XiaomiSendOutcome> {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        if (!isSessionActive()) {
            return XiaomiResult.Success(
                XiaomiSendOutcome(dispatched = false, queued = false, droppedDueToIdle = true, forceUnlocked = false),
            )
        }
        val scheduled = scheduler.enqueueOrBegin(frame, nowMs)
        if (scheduled is XiaomiResult.Failure) return recordFailure(scheduled.code, scheduled.detail)
        val (dispatch, forceUnlocked) = (scheduled as XiaomiResult.Success).value
        if (dispatch == null) {
            return XiaomiResult.Success(
                XiaomiSendOutcome(dispatched = false, queued = true, droppedDueToIdle = false, forceUnlocked = forceUnlocked),
            )
        }
        return dispatchLoop(dispatch, nowMs, forceUnlocked)
    }

    fun onAckReceived(seq: UByte, success: Boolean, nowMs: Long, error: XiaomiErrorCode? = null) {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        if (!scheduler.completeBySeqOnly(seq)) return
        if (success) {
            onFrameDelivered?.invoke(seq, nowMs)
            scheduler.pollNextIfIdle(nowMs, drainIfActive = isSessionActive())?.let { next ->
                dispatchLoop(next, nowMs, initialForceUnlocked = false)
            }
        } else {
            recordFailure(error ?: XiaomiErrorCode.BLE_LINK_LOST, "ACK_NACK")
        }
    }

    fun tick(nowMs: Long): Boolean {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        val (unlocked, next) = scheduler.tickForceUnlock(nowMs, drainIfActive = isSessionActive())
        if (next != null) dispatchLoop(next, nowMs, initialForceUnlocked = unlocked)
        return unlocked
    }

    fun pingForeground(isDashboardInForeground: Boolean): XiaomiResult<WatchPreFlightInfo?> {
        if (!isDashboardInForeground) return XiaomiResult.Success(null)
        return when (val res = client.ping()) {
            is XiaomiResult.Success -> {
                synchronized(lock) { lastError = null }
                XiaomiResult.Success(res.value)
            }
            is XiaomiResult.Failure -> recordFailure(res.code, res.detail)
        }
    }

    fun yieldToCompanion() {
        synchronized(lock) {
            sessionActive = false
            lastError = null
        }
        scheduler.resetAll()
        client.releaseSession()
    }

    private fun dispatchLoop(
        initial: XiaomiInFlightDispatch,
        initialNowMs: Long,
        initialForceUnlocked: Boolean,
    ): XiaomiResult<XiaomiSendOutcome> = scheduler.dispatchLoop(
        initial = initial,
        initialNowMs = initialNowMs,
        initialForceUnlocked = initialForceUnlocked,
        canDrain = ::isSessionActive,
        resolveNowMs = ::resolveCallbackNowMs,
        onDelivered = { seq, ts -> onFrameDelivered?.invoke(seq, ts) },
        onFailure = ::recordFailure,
        transmit = { frame, onAck -> client.sendMessage(frame, onAck) },
    )

    private fun resolveCallbackNowMs(fallbackNowMs: Long): Long =
        clockMs?.invoke() ?: synchronized(lock) { maxOf(lastObservedNowMs, fallbackNowMs) }

    private fun recordFailure(code: XiaomiErrorCode, detail: String): XiaomiResult.Failure {
        synchronized(lock) { lastError = code }
        onTransportError?.invoke(code)
        return XiaomiResult.Failure(code, detail)
    }

    companion object {
        const val REQUIRED_FREE_STORAGE_MB: Int = XiaomiTxScheduler.REQUIRED_FREE_STORAGE_MB
        const val REQUIRED_MIN_BATTERY_PCT: Int = XiaomiTxScheduler.REQUIRED_MIN_BATTERY_PCT
        const val FORCE_UNLOCK_MS: Long = XiaomiTxScheduler.FORCE_UNLOCK_MS
        const val MAX_P0_QUEUE_SIZE: Int = XiaomiTxScheduler.MAX_P0_QUEUE_SIZE
        val PREPARE_RETRY_BACKOFF_MS: List<Long> = XiaomiTxScheduler.PREPARE_RETRY_BACKOFF_MS
        val COMPANION_PACKAGES: Set<String> = setOf("com.xiaomi.wearable", "com.mi.health")
    }
}
