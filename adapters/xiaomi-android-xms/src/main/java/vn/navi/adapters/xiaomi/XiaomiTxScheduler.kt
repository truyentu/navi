package vn.navi.adapters.xiaomi

internal data class XiaomiInFlightDispatch(
    val token: Long,
    val frame: XiaomiTxFrame,
)

internal class XiaomiTxScheduler(
    private val forceUnlockMs: Long = FORCE_UNLOCK_MS,
    private val maxP0QueueSize: Int = MAX_P0_QUEUE_SIZE,
) {
    private val lock = Any()
    private val p0Queue = ArrayDeque<XiaomiTxFrame>(maxP0QueueSize)
    private var p1Latest: XiaomiTxFrame? = null
    private var p2Latest: XiaomiTxFrame? = null
    private var transferring: Boolean = false
    private var inFlightSeq: UByte? = null
    private var inFlightToken: Long = 0L
    private var nextToken: Long = 1L
    private var inFlightStartedAtMs: Long = 0L
    private var forceUnlocks: Int = 0

    fun isTransferring(): Boolean = synchronized(lock) { transferring }
    fun forceUnlockCount(): Int = synchronized(lock) { forceUnlocks }

    fun enqueueOrBegin(frame: XiaomiTxFrame, nowMs: Long): XiaomiResult<Pair<XiaomiInFlightDispatch?, Boolean>> =
        synchronized(lock) {
            val unlocked = checkForceUnlockLocked(nowMs)
            if (transferring) {
                return@synchronized when (val enq = enqueueLocked(frame)) {
                    is XiaomiResult.Success -> XiaomiResult.Success(null to unlocked)
                    is XiaomiResult.Failure -> enq
                }
            }
            val nextToSend = if (frame.priority == XiaomiTxPriority.P0_CRITICAL && p0Queue.size >= maxP0QueueSize) {
                val head = p0Queue.removeFirst()
                p0Queue.addLast(frame)
                head
            } else {
                enqueueLocked(frame)
                pollNextLocked()!!
            }
            XiaomiResult.Success(beginLocked(nextToSend, nowMs) to unlocked)
        }

    fun completeByTokenOnly(token: Long, ackSeq: UByte): Boolean = synchronized(lock) {
        if (!transferring || inFlightToken != token || inFlightSeq != ackSeq) return@synchronized false
        clearInFlightLocked()
        true
    }

    fun completeBySeqOnly(ackSeq: UByte): Boolean = synchronized(lock) {
        if (!transferring || inFlightSeq != ackSeq) return@synchronized false
        clearInFlightLocked()
        true
    }

    fun pollNextIfIdle(nowMs: Long, drainIfActive: Boolean): XiaomiInFlightDispatch? = synchronized(lock) {
        if (!drainIfActive || transferring) return@synchronized null
        pollNextLocked()?.let { beginLocked(it, nowMs) }
    }

    fun cancelToken(token: Long) = synchronized(lock) {
        if (inFlightToken == token) clearInFlightLocked()
    }

    fun tickForceUnlock(nowMs: Long, drainIfActive: Boolean): Pair<Boolean, XiaomiInFlightDispatch?> =
        synchronized(lock) {
            val unlocked = checkForceUnlockLocked(nowMs)
            val next = if (drainIfActive && !transferring) {
                pollNextLocked()?.let { beginLocked(it, nowMs) }
            } else {
                null
            }
            unlocked to next
        }

    fun clearPendingOnly() = synchronized(lock) {
        p0Queue.clear()
        p1Latest = null
        p2Latest = null
    }

    fun resetAll() = synchronized(lock) {
        p0Queue.clear()
        p1Latest = null
        p2Latest = null
        clearInFlightLocked()
    }

    fun dispatchLoop(
        initial: XiaomiInFlightDispatch,
        initialNowMs: Long,
        initialForceUnlocked: Boolean,
        canDrain: () -> Boolean,
        resolveNowMs: (Long) -> Long,
        onDelivered: (UByte, Long) -> Unit,
        onFailure: (XiaomiErrorCode, String) -> XiaomiResult.Failure,
        transmit: (XiaomiTxFrame, (UByte, Boolean, XiaomiErrorCode?) -> Unit) -> XiaomiResult<Unit>,
    ): XiaomiResult<XiaomiSendOutcome> {
        var current: XiaomiInFlightDispatch? = initial
        var currentNowMs = initialNowMs
        var firstOutcome: XiaomiResult<XiaomiSendOutcome>? = null

        while (current != null) {
            val dispatch = current
            current = null
            val dispatchNowMs = currentNowMs
            val callThread = Thread.currentThread()
            var inSyncCall = true
            var syncDone = false
            var syncFailure: XiaomiErrorCode? = null

            val res = try {
                transmit(dispatch.frame) { ackSeq, ok, err ->
                    val callbackNow = resolveNowMs(dispatchNowMs)
                    if (!completeByTokenOnly(dispatch.token, ackSeq)) return@transmit
                    val isSync = Thread.currentThread() === callThread && inSyncCall
                    if (ok) {
                        onDelivered(ackSeq, callbackNow)
                    } else {
                        val failCode = err ?: XiaomiErrorCode.BLE_LINK_LOST
                        onFailure(failCode, "ACK_NACK")
                        if (isSync) syncFailure = failCode
                    }
                    if (isSync) {
                        syncDone = true
                        currentNowMs = callbackNow
                    } else if (ok && canDrain()) {
                        pollNextIfIdle(callbackNow, drainIfActive = true)?.let { next ->
                            dispatchLoop(next, callbackNow, false, canDrain, resolveNowMs, onDelivered, onFailure, transmit)
                        }
                    }
                }
            } catch (se: SecurityException) {
                XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, "SECURITY_EXCEPTION:${se.message.orEmpty()}")
            } catch (ex: Exception) {
                XiaomiResult.Failure(XiaomiErrorCode.BLE_LINK_LOST, "TRANSPORT_EXCEPTION:${ex.javaClass.simpleName}")
            } finally {
                inSyncCall = false
            }

            val stepOutcome: XiaomiResult<XiaomiSendOutcome> = when {
                res is XiaomiResult.Failure -> {
                    cancelToken(dispatch.token)
                    if (syncFailure == null) onFailure(res.code, res.detail) else res
                }
                syncFailure != null -> XiaomiResult.Failure(syncFailure!!, "SYNC_ACK_FAILED")
                else -> XiaomiResult.Success(
                    XiaomiSendOutcome(dispatched = true, queued = false, droppedDueToIdle = false, forceUnlocked = initialForceUnlocked),
                )
            }
            if (firstOutcome == null) firstOutcome = stepOutcome
            if (res is XiaomiResult.Failure || syncFailure != null) break
            if (syncDone && canDrain()) {
                current = pollNextIfIdle(currentNowMs, drainIfActive = true)
            }
        }
        return firstOutcome!!
    }

    private fun enqueueLocked(frame: XiaomiTxFrame): XiaomiResult<Unit> = when (frame.priority) {
        XiaomiTxPriority.P0_CRITICAL -> {
            if (p0Queue.size >= maxP0QueueSize) {
                XiaomiResult.Failure(XiaomiErrorCode.BLE_QUEUE_FULL, "XIAOMI_P0_QUEUE_FULL")
            } else {
                p0Queue.addLast(frame)
                XiaomiResult.Success(Unit)
            }
        }
        XiaomiTxPriority.P1_LATEST_TELEMETRY -> { p1Latest = frame; XiaomiResult.Success(Unit) }
        XiaomiTxPriority.P2_PREEMPTIBLE_MAP -> { p2Latest = frame; XiaomiResult.Success(Unit) }
    }

    private fun beginLocked(frame: XiaomiTxFrame, nowMs: Long): XiaomiInFlightDispatch {
        val token = nextToken++
        transferring = true
        inFlightSeq = frame.seq
        inFlightToken = token
        inFlightStartedAtMs = nowMs
        return XiaomiInFlightDispatch(token = token, frame = frame)
    }

    private fun clearInFlightLocked() {
        transferring = false
        inFlightSeq = null
        inFlightToken = 0L
    }

    private fun pollNextLocked(): XiaomiTxFrame? = when {
        p0Queue.isNotEmpty() -> p0Queue.removeFirst()
        p1Latest != null -> p1Latest.also { p1Latest = null }
        p2Latest != null -> p2Latest.also { p2Latest = null }
        else -> null
    }

    private fun checkForceUnlockLocked(nowMs: Long): Boolean {
        if (!transferring) return false
        if (nowMs < inFlightStartedAtMs) {
            inFlightStartedAtMs = nowMs
            return false
        }
        if ((nowMs - inFlightStartedAtMs) < forceUnlockMs) return false
        clearInFlightLocked()
        p2Latest = null
        forceUnlocks++
        return true
    }

    companion object {
        const val FORCE_UNLOCK_MS: Long = 800L
        const val MAX_P0_QUEUE_SIZE: Int = 8
        const val REQUIRED_FREE_STORAGE_MB: Int = 5
        const val REQUIRED_MIN_BATTERY_PCT: Int = 15
        val PREPARE_RETRY_BACKOFF_MS: List<Long> = listOf(1_000L, 2_000L, 4_000L)

        fun validatePreFlightResources(
            info: WatchPreFlightInfo,
            appId: String,
            minRequiredVersion: String,
            requireInstalled: Boolean,
        ): XiaomiResult<WatchPreFlightInfo> {
            if (info.freeStorageMb < REQUIRED_FREE_STORAGE_MB) {
                return XiaomiResult.Failure(XiaomiErrorCode.WATCH_STORAGE_LOW, "freeMb=${info.freeStorageMb}")
            }
            if (info.batteryPct < REQUIRED_MIN_BATTERY_PCT) {
                return XiaomiResult.Failure(XiaomiErrorCode.WATCH_BATTERY_LOW, "batteryPct=${info.batteryPct}")
            }
            val installedVer = info.installedApps[appId]
            if (requireInstalled && installedVer == null) {
                return XiaomiResult.Failure(XiaomiErrorCode.WATCH_APP_OUTDATED, "APP_NOT_INSTALLED")
            }
            if (installedVer != null && !XiaomiAuthKeyFilter.isVersionAtLeast(installedVer, minRequiredVersion)) {
                return XiaomiResult.Failure(XiaomiErrorCode.WATCH_APP_OUTDATED, "installed=$installedVer")
            }
            return XiaomiResult.Success(info)
        }

        suspend fun prepareInstallWithBackoff(
            sleeper: suspend (Long) -> Unit,
            prepareCall: () -> XiaomiResult<Unit>,
        ): XiaomiResult<Unit> {
            var lastFailure = XiaomiResult.Failure(XiaomiErrorCode.BLE_INSTALL_PREPARE_TIMEOUT)
            for (attempt in 0..PREPARE_RETRY_BACKOFF_MS.size) {
                when (val res = prepareCall()) {
                    is XiaomiResult.Success -> return res
                    is XiaomiResult.Failure -> {
                        lastFailure = res
                        if (res.code != XiaomiErrorCode.BLE_INSTALL_PREPARE_TIMEOUT) return res
                        if (attempt < PREPARE_RETRY_BACKOFF_MS.size) {
                            sleeper(PREPARE_RETRY_BACKOFF_MS[attempt])
                        }
                    }
                }
            }
            return lastFailure
        }
    }
}
