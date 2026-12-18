package vn.navi.adapters.huawei

class SingleInFlightQueue(
    private val forceUnlockMs: Long = FORCE_UNLOCK_MS,
    private val maxP0QueueSize: Int = MAX_P0_QUEUE_SIZE,
    private val stuckForceUnlockThreshold: Int = STUCK_FORCE_UNLOCK_THRESHOLD,
) {
    private val lock = Any()
    private val p0Queue = ArrayDeque<HuaweiTxFrame>(maxP0QueueSize)
    private var p1Latest: HuaweiTxFrame? = null
    private var p2Latest: HuaweiTxFrame? = null
    private var transferring: Boolean = false
    private var activeToken: Long? = null
    private var startedAtMs: Long = 0L
    private var nextToken: Long = 1L
    private var totalForceUnlocks: Int = 0
    private var consecutiveStalls: Int = 0

    val isTransferring: Boolean
        get() = synchronized(lock) { transferring }

    val inFlightToken: Long?
        get() = synchronized(lock) { activeToken }

    val forceUnlockCount: Int
        get() = synchronized(lock) { totalForceUnlocks }

    val consecutiveForceUnlocks: Int
        get() = synchronized(lock) { consecutiveStalls }

    val isUpdatingStuckSuspected: Boolean
        get() = synchronized(lock) { consecutiveStalls >= stuckForceUnlockThreshold }

    fun pendingCount(): Int = synchronized(lock) {
        p0Queue.size + (if (p1Latest != null) 1 else 0) + (if (p2Latest != null) 1 else 0)
    }

    fun enqueue(frame: HuaweiTxFrame): HuaweiResult<Unit> = synchronized(lock) { enqueueLocked(frame) }

    fun enqueueOrBegin(
        frame: HuaweiTxFrame,
        nowMs: Long,
    ): HuaweiResult<Pair<InFlightDispatch?, Boolean>> = synchronized(lock) {
        val unlock = checkForceUnlockLocked(nowMs)
        if (unlock.updatingStuckDetected) {
            return@synchronized HuaweiResult.Failure(
                HuaweiErrorCode.HUAWEI_UPDATING_STUCK,
                "CONSECUTIVE_FORCE_UNLOCK_STALL",
            )
        }
        if (transferring) {
            return@synchronized when (val enq = enqueueLocked(frame)) {
                is HuaweiResult.Success -> HuaweiResult.Success(null to unlock.unlocked)
                is HuaweiResult.Failure -> enq
            }
        }
        val nextFrame = if (frame.priority == HuaweiTxPriority.P0_CRITICAL && p0Queue.size >= maxP0QueueSize) {
            val head = p0Queue.removeFirst()
            p0Queue.addLast(frame)
            head
        } else {
            enqueueLocked(frame)
            pollNextLocked()!!
        }
        HuaweiResult.Success(beginLocked(nextFrame, nowMs) to unlock.unlocked)
    }

    fun pollNextForDispatch(nowMs: Long): InFlightDispatch? = synchronized(lock) {
        if (transferring) return@synchronized null
        pollNextLocked()?.let { beginLocked(it, nowMs) }
    }

    fun completeTransfer(token: Long, success: Boolean): Boolean = synchronized(lock) {
        if (!transferring || activeToken != token) return@synchronized false
        transferring = false
        activeToken = null
        if (success) {
            consecutiveStalls = 0
        }
        true
    }

    fun checkForceUnlock(nowMs: Long): ForceUnlockEvent = synchronized(lock) { checkForceUnlockLocked(nowMs) }

    private fun enqueueLocked(frame: HuaweiTxFrame): HuaweiResult<Unit> = when (frame.priority) {
        HuaweiTxPriority.P0_CRITICAL -> {
            if (p0Queue.size >= maxP0QueueSize) {
                HuaweiResult.Failure(HuaweiErrorCode.BLE_QUEUE_FULL, "HUAWEI_P0_QUEUE_FULL")
            } else {
                p0Queue.addLast(frame)
                HuaweiResult.Success(Unit)
            }
        }
        HuaweiTxPriority.P1_LATEST_TELEMETRY -> { p1Latest = frame; HuaweiResult.Success(Unit) }
        HuaweiTxPriority.P2_PREEMPTIBLE_MAP -> { p2Latest = frame; HuaweiResult.Success(Unit) }
    }

    private fun pollNextLocked(): HuaweiTxFrame? = when {
        p0Queue.isNotEmpty() -> p0Queue.removeFirst()
        p1Latest != null -> p1Latest.also { p1Latest = null }
        p2Latest != null -> p2Latest.also { p2Latest = null }
        else -> null
    }

    private fun beginLocked(frame: HuaweiTxFrame, nowMs: Long): InFlightDispatch {
        val token = nextToken++
        transferring = true
        activeToken = token
        startedAtMs = nowMs
        return InFlightDispatch(token = token, frame = frame)
    }

    private fun checkForceUnlockLocked(nowMs: Long): ForceUnlockEvent {
        if (!transferring) return ForceUnlockEvent(unlocked = false, updatingStuckDetected = false)
        if (nowMs < startedAtMs) {
            startedAtMs = nowMs
            return ForceUnlockEvent(unlocked = false, updatingStuckDetected = false)
        }
        if ((nowMs - startedAtMs) < forceUnlockMs) {
            return ForceUnlockEvent(unlocked = false, updatingStuckDetected = false)
        }
        transferring = false
        activeToken = null
        p2Latest = null
        totalForceUnlocks++
        consecutiveStalls++
        return ForceUnlockEvent(
            unlocked = true,
            updatingStuckDetected = consecutiveStalls >= stuckForceUnlockThreshold,
        )
    }

    fun clearPendingOnly() = synchronized(lock) {
        p0Queue.clear()
        p1Latest = null
        p2Latest = null
    }

    fun clearSession() = synchronized(lock) {
        p0Queue.clear()
        p1Latest = null
        p2Latest = null
        transferring = false
        activeToken = null
        consecutiveStalls = 0
    }

    companion object {
        const val FORCE_UNLOCK_MS: Long = 1_500L
        const val MAX_P0_QUEUE_SIZE: Int = 8
        const val STUCK_FORCE_UNLOCK_THRESHOLD: Int = 3
    }
}
