package vn.navi.adapters.huawei

class WearEngineAdapter(
    private val client: WearEngineClient,
    private val encoding: HuaweiPayloadEncoding = HuaweiPayloadEncoding.BASE64_WRAP,
    private val queue: SingleInFlightQueue = SingleInFlightQueue(),
    private val clockMs: (() -> Long)? = null,
    private val onFrameDelivered: ((seq: UByte, nowMs: Long) -> Unit)? = null,
    private val onTransportError: ((HuaweiErrorCode) -> Unit)? = null,
) {
    private val lock = Any()
    private val lifecycleLock = Any()
    private var sessionActive: Boolean = false
    private var connectedDevice: HuaweiWatchDevice? = null
    private var receiverRegistered: Boolean = false
    private var updatingStuckLatched: Boolean = false
    private var blockedFileTransfers: Int = 0
    private var lastObservedNowMs: Long = 0L
    private var lastError: HuaweiErrorCode? = null

    fun hasCompanionInstalled(): Boolean = client.isCompanionInstalled()
    fun isSessionActive(): Boolean = synchronized(lock) { sessionActive }
    fun isTransferring(): Boolean = queue.isTransferring
    fun isReceiverRegistered(): Boolean = synchronized(lock) { receiverRegistered }
    fun forceUnlockCount(): Int = queue.forceUnlockCount
    fun blockedFileTransferAttempts(): Int = synchronized(lock) { blockedFileTransfers }
    fun lastErrorCode(): HuaweiErrorCode? = synchronized(lock) { lastError }
    fun connectedDevice(): HuaweiWatchDevice? = synchronized(lock) { connectedDevice }

    fun setSessionActive(active: Boolean) {
        synchronized(lock) { sessionActive = active }
        if (!active) {
            queue.clearPendingOnly()
        }
    }

    fun connect(onWatchBytes: (ByteArray) -> Unit): HuaweiResult<HuaweiWatchDevice> = synchronized(lifecycleLock) {
        if (!client.isCompanionInstalled()) {
            return@synchronized recordFailure(HuaweiErrorCode.HUAWEI_WE_ERROR, "COMPANION_NOT_INSTALLED")
        }
        val device = when (val queried = client.queryConnectedDevice()) {
            is HuaweiResult.Success -> queried.value
            is HuaweiResult.Failure -> return@synchronized recordFailure(queried.code, queried.detail)
        }
        if (device.isUpdatingScreen) {
            return@synchronized recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "WATCH_UPDATING_SCREEN")
        }
        val reg = client.registerReceiver { rawInbound ->
            HuaweiWireCodec.decodeInboundPayload(encoding, rawInbound) { code, detail ->
                recordFailure(code, detail)
            }?.let(onWatchBytes)
        }
        if (reg is HuaweiResult.Failure) {
            return@synchronized recordFailure(reg.code, reg.detail)
        }
        synchronized(lock) {
            connectedDevice = device
            receiverRegistered = true
            lastError = null
        }
        HuaweiResult.Success(device)
    }

    fun sendFrame(frame: HuaweiTxFrame, nowMs: Long): HuaweiResult<HuaweiSendOutcome> {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        if (!isSessionActive()) {
            return HuaweiResult.Success(
                HuaweiSendOutcome(dispatched = false, queued = false, droppedDueToIdle = true, forceUnlocked = false),
            )
        }
        if (isUpdatingStuck()) {
            return recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "SESSION_STUCK_CLEAR_REQUIRED")
        }
        if (connectedDevice() == null) {
            return recordFailure(HuaweiErrorCode.BLE_LINK_LOST, "WEAR_ENGINE_NOT_CONNECTED")
        }
        val wirePayload = when (val encoded = HuaweiWireCodec.encodeOutboundPayload(encoding, frame.payload)) {
            is HuaweiResult.Success -> encoded.value
            is HuaweiResult.Failure -> return recordFailure(encoded.code, encoded.detail)
        }

        val scheduled = queue.enqueueOrBegin(frame, nowMs)
        if (scheduled is HuaweiResult.Failure) {
            return recordFailure(scheduled.code, scheduled.detail)
        }
        val (dispatch, forceUnlocked) = (scheduled as HuaweiResult.Success).value
        if (dispatch == null) {
            return HuaweiResult.Success(
                HuaweiSendOutcome(dispatched = false, queued = true, droppedDueToIdle = false, forceUnlocked = forceUnlocked),
            )
        }
        return dispatchLoop(
            initial = dispatch,
            initialNowMs = nowMs,
            initialForceUnlocked = forceUnlocked,
            preEncodedFrame = frame,
            preEncodedWire = wirePayload,
        )
    }

    fun tick(nowMs: Long): HuaweiResult<Boolean> {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        if (isUpdatingStuck()) {
            return recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "SESSION_STUCK_CLEAR_REQUIRED")
        }
        val unlock = queue.checkForceUnlock(nowMs)
        if (unlock.updatingStuckDetected) {
            return recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "CONSECUTIVE_FORCE_UNLOCK_STALL")
        }
        if (isSessionActive() && connectedDevice() != null && !queue.isTransferring) {
            queue.pollNextForDispatch(nowMs)?.let { next ->
                val dispatched = dispatchLoop(next, nowMs, initialForceUnlocked = unlock.unlocked)
                if (dispatched is HuaweiResult.Failure) return dispatched
            }
        }
        return HuaweiResult.Success(unlock.unlocked)
    }

    fun requestFileTransferDuringNavigation(fileName: String, payloadSize: Int): HuaweiResult<Unit> {
        synchronized(lock) { blockedFileTransfers++ }
        return recordFailure(
            HuaweiErrorCode.HUAWEI_WE_ERROR,
            "FILE_TRANSFER_FORBIDDEN_DURING_NAVIGATION:$fileName:$payloadSize",
        )
    }

    fun pingForeground(isDashboardInForeground: Boolean): HuaweiResult<HuaweiWatchDevice?> {
        if (!isDashboardInForeground) return HuaweiResult.Success(null)
        if (isUpdatingStuck()) {
            return recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "SESSION_STUCK_CLEAR_REQUIRED")
        }
        return when (val res = client.pingWatch()) {
            is HuaweiResult.Success -> {
                if (res.value.isUpdatingScreen) {
                    recordFailure(HuaweiErrorCode.HUAWEI_UPDATING_STUCK, "WATCH_UPDATING_SCREEN")
                } else {
                    synchronized(lock) {
                        if (receiverRegistered) {
                            connectedDevice = res.value
                        }
                        lastError = null
                    }
                    HuaweiResult.Success(res.value)
                }
            }
            is HuaweiResult.Failure -> recordFailure(res.code, res.detail)
        }
    }

    fun clearSession() {
        queue.clearSession()
        synchronized(lock) {
            lastError = null
            updatingStuckLatched = false
        }
    }

    fun releaseConnection() = synchronized(lifecycleLock) {
        synchronized(lock) {
            sessionActive = false
            connectedDevice = null
            receiverRegistered = false
            updatingStuckLatched = false
            lastError = null
        }
        queue.clearSession()
        client.unregisterReceiver()
        client.release()
    }

    private fun isUpdatingStuck(): Boolean =
        synchronized(lock) { updatingStuckLatched } || queue.isUpdatingStuckSuspected

    private fun dispatchLoop(
        initial: InFlightDispatch,
        initialNowMs: Long,
        initialForceUnlocked: Boolean,
        preEncodedFrame: HuaweiTxFrame? = null,
        preEncodedWire: ByteArray? = null,
    ): HuaweiResult<HuaweiSendOutcome> {
        var current: InFlightDispatch? = initial
        var currentNowMs = initialNowMs
        var firstOutcome: HuaweiResult<HuaweiSendOutcome>? = null
        var cachedFrame = preEncodedFrame
        var cachedWire = preEncodedWire

        while (current != null) {
            val dispatch = current
            current = null
            val wirePayload = if (dispatch.frame === cachedFrame && cachedWire != null) {
                cachedWire.also { cachedFrame = null; cachedWire = null }
            } else {
                when (val encoded = HuaweiWireCodec.encodeOutboundPayload(encoding, dispatch.frame.payload)) {
                    is HuaweiResult.Success -> encoded.value
                    is HuaweiResult.Failure -> {
                        queue.completeTransfer(dispatch.token, success = false)
                        val fail = recordFailure(encoded.code, encoded.detail)
                        if (firstOutcome == null) firstOutcome = fail
                        break
                    }
                }
            }
            val dispatchNowMs = currentNowMs
            val callThread = Thread.currentThread()
            var inSyncCall = true
            var syncDone = false
            var syncFailure: HuaweiErrorCode? = null

            val sent = try {
                client.sendP2pMessage(wirePayload) { ok, sdkCode ->
                    val callbackNow = resolveCallbackNowMs(dispatchNowMs)
                    if (!queue.completeTransfer(dispatch.token, success = ok)) return@sendP2pMessage
                    val isSync = Thread.currentThread() === callThread && inSyncCall
                    var stopDrain = false
                    if (ok) {
                        onFrameDelivered?.invoke(dispatch.frame.seq, callbackNow)
                    } else {
                        val mapped = HuaweiWireCodec.mapSdkErrorCode(sdkCode)
                        recordFailure(mapped, "SDK_ERR:${sdkCode ?: -1}")
                        if (isSync) syncFailure = mapped
                        if (mapped == HuaweiErrorCode.HUAWEI_UPDATING_STUCK ||
                            mapped == HuaweiErrorCode.BLE_LINK_LOST ||
                            mapped == HuaweiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED
                        ) {
                            stopDrain = true
                        }
                    }
                    if (isSync) {
                        syncDone = true
                        currentNowMs = callbackNow
                    } else if (!stopDrain && isSessionActive() && connectedDevice() != null && !isUpdatingStuck()) {
                        queue.pollNextForDispatch(callbackNow)?.let { next ->
                            dispatchLoop(next, callbackNow, initialForceUnlocked = false)
                        }
                    }
                }
            } catch (se: SecurityException) {
                HuaweiResult.Failure(HuaweiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, "SECURITY_EXCEPTION:${se.message.orEmpty()}")
            } catch (ex: Exception) {
                HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "TRANSPORT_EXCEPTION:${ex.javaClass.simpleName}")
            } finally {
                inSyncCall = false
            }

            val stepOutcome: HuaweiResult<HuaweiSendOutcome> = when {
                sent is HuaweiResult.Failure -> {
                    queue.completeTransfer(dispatch.token, success = false)
                    if (syncFailure == null) recordFailure(sent.code, sent.detail) else sent
                }
                syncFailure != null -> HuaweiResult.Failure(syncFailure!!, "SYNC_SDK_ERROR")
                else -> HuaweiResult.Success(
                    HuaweiSendOutcome(dispatched = true, queued = false, droppedDueToIdle = false, forceUnlocked = initialForceUnlocked),
                )
            }
            if (firstOutcome == null) firstOutcome = stepOutcome
            if (sent is HuaweiResult.Failure || syncFailure != null) break
            if (syncDone && isSessionActive() && connectedDevice() != null && !isUpdatingStuck()) {
                current = queue.pollNextForDispatch(currentNowMs)
            }
        }
        return firstOutcome!!
    }

    private fun resolveCallbackNowMs(fallbackNowMs: Long): Long =
        clockMs?.invoke() ?: synchronized(lock) { maxOf(lastObservedNowMs, fallbackNowMs) }

    private fun recordFailure(code: HuaweiErrorCode, detail: String): HuaweiResult.Failure {
        synchronized(lock) {
            lastError = code
            if (code == HuaweiErrorCode.HUAWEI_UPDATING_STUCK) {
                updatingStuckLatched = true
            }
            if (code == HuaweiErrorCode.BLE_LINK_LOST || code == HuaweiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED) {
                connectedDevice = null
                receiverRegistered = false
            }
        }
        onTransportError?.invoke(code)
        return HuaweiResult.Failure(code, detail)
    }

    companion object {
        const val MAX_BASE64_BYTES: Int = HuaweiWireCodec.MAX_WIRE_BYTES
        const val COMPANION_PACKAGE: String = "com.huawei.health"
        const val SDK_ERR_SECURITY_DENIED: Int = HuaweiWireCodec.SDK_ERR_SECURITY_DENIED
        const val SDK_ERR_NO_DEVICE_OR_DISCONNECTED: Int = HuaweiWireCodec.SDK_ERR_NO_DEVICE_OR_DISCONNECTED
        const val SDK_ERR_WEARENGINE_GENERIC: Int = HuaweiWireCodec.SDK_ERR_WEARENGINE_GENERIC
        const val SDK_ERR_UPDATING_STUCK: Int = HuaweiWireCodec.SDK_ERR_UPDATING_STUCK
    }
}
