package vn.navi.adapters.xiaomi

import kotlinx.coroutines.delay

class BleV2FallbackAdapter(
    private val gatt: BleV2GattClient,
    private val crypto: BleV2CryptoBridge,
    private val sleeper: suspend (Long) -> Unit = { delay(it) },
    private val clockMs: (() -> Long)? = null,
    private val onFrameDelivered: ((seq: UByte, nowMs: Long) -> Unit)? = null,
    private val onTransportError: ((XiaomiErrorCode) -> Unit)? = null,
) {
    private val lock = Any()
    private val gattLifecycleLock = Any()
    private val scheduler = XiaomiTxScheduler(FORCE_UNLOCK_MS, MAX_P0_QUEUE_SIZE)
    private var connected: Boolean = false
    private var authenticated: Boolean = false
    private var sessionActive: Boolean = false
    private var idleSinceMs: Long? = null
    private var lastObservedNowMs: Long = 0L
    private var connectionEpoch: Long = 0L
    private var yieldCount: Int = 0
    private var lastError: XiaomiErrorCode? = null

    fun isConnected(): Boolean = synchronized(lock) { connected && authenticated }
    fun isSessionActive(): Boolean = synchronized(lock) { sessionActive }
    fun isTransferring(): Boolean = scheduler.isTransferring()
    fun forceUnlockCount(): Int = scheduler.forceUnlockCount()
    fun yieldCount(): Int = synchronized(lock) { yieldCount }
    fun lastErrorCode(): XiaomiErrorCode? = synchronized(lock) { lastError }

    fun setSessionActive(active: Boolean) {
        synchronized(lock) {
            sessionActive = active
            if (active) idleSinceMs = null
        }
        if (!active) scheduler.clearPendingOnly()
    }

    fun connectAndAuthenticate(
        rawAuthKeyCandidates: List<String>,
        phoneNonce16: ByteArray,
        capabilityMask: UInt = XiaomiAuthKeyFilter.DEFAULT_LEAST_PRIVILEGE_CAPABILITY,
        phoneName: String = "NaviAndroid",
    ): XiaomiResult<Int> {
        if (phoneNonce16.size != 16 || phoneName.isBlank()) {
            return recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "INVALID_NONCE_OR_NAME")
        }
        val capCheck = XiaomiAuthKeyFilter.validateLeastPrivilegeCapability(capabilityMask)
        if (capCheck is XiaomiResult.Failure) return recordFailure(capCheck.code, capCheck.detail)

        val candidates = when (val filtered = XiaomiAuthKeyFilter.extractCandidates(rawAuthKeyCandidates)) {
            is AuthKeyFilterResult.MaskedDetected ->
                return recordFailure(XiaomiErrorCode.BLE_AUTH_KEY_MASKED, "masked=${filtered.maskedSamples}")
            is AuthKeyFilterResult.NoValidCandidates ->
                return recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "NO_VALID_AUTH_KEY")
            is AuthKeyFilterResult.ValidCandidates -> filtered
        }

        return synchronized(gattLifecycleLock) {
            synchronized(lock) {
                connectionEpoch++
                connected = false
                authenticated = false
                sessionActive = false
                idleSinceMs = null
            }
            scheduler.resetAll()
            val conn = gatt.connect()
            if (conn is XiaomiResult.Failure) return@synchronized recordFailure(conn.code, conn.detail)

            val step1Bytes = runCatching { crypto.startAuth(phoneNonce16) }.getOrElse {
                return@synchronized failAndDisconnect(XiaomiErrorCode.INVALID_BLE_INPUT, "STEP1_BUILD_FAILED")
            }
            val challenge = when (val res = gatt.exchangeStep1(step1Bytes)) {
                is XiaomiResult.Success -> res.value
                is XiaomiResult.Failure -> return@synchronized failAndDisconnect(res.code, res.detail)
            }
            val step2 = runCatching {
                crypto.verifyStep2Candidates(phoneNonce16, challenge.watchNonce16, challenge.watchHmac32, candidates.keys)
            }.getOrElse {
                return@synchronized failAndDisconnect(XiaomiErrorCode.INVALID_BLE_INPUT, "STEP2_VERIFY_FAILED")
            }
            val matchedIdx = step2.matchedCandidateIndex
            if (!step2.matched || matchedIdx == null) {
                val code = if (candidates.sawMaskedEntries) XiaomiErrorCode.BLE_AUTH_KEY_MASKED else XiaomiErrorCode.BLE_AUTH_KEY_REJECTED
                return@synchronized failAndDisconnect(code, "AUTH_KEY_MISMATCH")
            }

            val step3Bytes = runCatching { crypto.buildStep3(capabilityMask, phoneName) }.getOrElse {
                return@synchronized failAndDisconnect(XiaomiErrorCode.INVALID_BLE_INPUT, "STEP3_BUILD_FAILED")
            }
            val step3Sent = gatt.sendStep3(step3Bytes)
            if (step3Sent is XiaomiResult.Failure) return@synchronized failAndDisconnect(step3Sent.code, step3Sent.detail)

            synchronized(lock) {
                connected = true; authenticated = true; idleSinceMs = null; lastError = null
            }
            XiaomiResult.Success(matchedIdx)
        }
    }

    suspend fun installOfflineRpk(pkg: OfflineRpkPackage): XiaomiResult<WatchPreFlightInfo> {
        val verified = XiaomiAuthKeyFilter.verifyOfflineRpkPackage(pkg)
        if (verified is XiaomiResult.Failure) return recordFailure(verified.code, verified.detail)
        if (!isConnected()) return recordFailure(XiaomiErrorCode.BLE_LINK_LOST, "NOT_AUTHENTICATED")

        val listed = when (val res = gatt.getInstalledList()) {
            is XiaomiResult.Success -> res.value
            is XiaomiResult.Failure -> return recordFailure(res.code, res.detail)
        }
        val preFlight = XiaomiTxScheduler.validatePreFlightResources(listed, pkg.appId, "0.0.0", requireInstalled = false)
        if (preFlight is XiaomiResult.Failure) return recordFailure(preFlight.code, preFlight.detail)

        val prepared = XiaomiTxScheduler.prepareInstallWithBackoff(sleeper) {
            gatt.prepareInstallApp(pkg.appId, pkg.bytes.size)
        }
        if (prepared is XiaomiResult.Failure) return recordFailure(prepared.code, prepared.detail)

        return when (val pushed = gatt.pushOfflineRpkBytes(pkg.appId, pkg.bytes)) {
            is XiaomiResult.Success -> XiaomiResult.Success(listed)
            is XiaomiResult.Failure -> recordFailure(pushed.code, pushed.detail)
        }
    }

    fun uninstallOfflineRpk(appId: String): XiaomiResult<Unit> {
        if (appId.isBlank()) return recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "BLANK_APP_ID")
        if (!isConnected()) return recordFailure(XiaomiErrorCode.BLE_LINK_LOST, "NOT_AUTHENTICATED")
        return when (val res = gatt.uninstallApp(appId)) {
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
        if (!isConnected()) return recordFailure(XiaomiErrorCode.BLE_LINK_LOST, "BLE_DISCONNECTED")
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

    fun onEncryptedBytesReceived(ciphertext: ByteArray): XiaomiResult<ByteArray> {
        if (ciphertext.isEmpty()) return recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "EMPTY_CIPHERTEXT")
        if (!isConnected()) return recordFailure(XiaomiErrorCode.BLE_LINK_LOST, "NOT_AUTHENTICATED")
        return runCatching { XiaomiResult.Success(crypto.decryptFrame(ciphertext)) }
            .getOrElse { recordFailure(XiaomiErrorCode.INVALID_BLE_INPUT, "DECRYPT_FAILED") }
    }

    fun tick(nowMs: Long): Boolean {
        synchronized(lock) { lastObservedNowMs = maxOf(lastObservedNowMs, nowMs) }
        val (unlocked, next) = scheduler.tickForceUnlock(nowMs, drainIfActive = isSessionActive() && isConnected())
        if (next != null) dispatchLoop(next, nowMs, initialForceUnlocked = unlocked)
        return unlocked
    }

    fun markTripIdle(nowMs: Long) {
        synchronized(lock) {
            sessionActive = false
            if (idleSinceMs == null) idleSinceMs = nowMs
        }
        scheduler.clearPendingOnly()
        runCatching { crypto.shouldYieldIdle(nowMs.coerceAtLeast(0L).toULong()) }
    }

    fun remainingIdleYieldMs(nowMs: Long): Long = synchronized(lock) {
        if (!connected || sessionActive) return@synchronized 0L
        val since = idleSinceMs
        if (since == null) {
            idleSinceMs = nowMs
            return@synchronized AUTO_YIELD_IDLE_MS
        }
        // A timer read can predate the foreground IDLE transition. Keep the original deadline.
        if (nowMs < since) return@synchronized AUTO_YIELD_IDLE_MS
        (AUTO_YIELD_IDLE_MS - (nowMs - since)).coerceAtLeast(0L)
    }

    fun checkAutoYieldIdle(nowMs: Long): Boolean {
        var notifyCrypto = false
        var yieldedEpoch: Long? = null
        synchronized(lock) {
            if (!connected || sessionActive) return false
            val since = idleSinceMs
            if (since == null) {
                idleSinceMs = nowMs; notifyCrypto = true
            } else if (nowMs >= since && nowMs - since >= AUTO_YIELD_IDLE_MS) {
                connected = false; authenticated = false; idleSinceMs = null; lastError = null
                yieldCount++; yieldedEpoch = connectionEpoch; notifyCrypto = true
            }
        }
        if (notifyCrypto) runCatching { crypto.shouldYieldIdle(nowMs.coerceAtLeast(0L).toULong()) }
        val epochToClose = yieldedEpoch ?: return false
        synchronized(gattLifecycleLock) {
            if (synchronized(lock) { connectionEpoch == epochToClose }) {
                scheduler.resetAll()
                gatt.disconnectAndYield()
            }
        }
        return true
    }

    fun yieldToCompanionNow() = synchronized(gattLifecycleLock) {
        val hadConnection = synchronized(lock) {
            val prev = connected || authenticated
            connected = false; authenticated = false; sessionActive = false; idleSinceMs = null; lastError = null
            if (prev) { connectionEpoch++; yieldCount++ }
            prev
        }
        scheduler.resetAll()
        if (hadConnection) gatt.disconnectAndYield()
    }

    fun pingForeground(isDashboardInForeground: Boolean): XiaomiResult<WatchPreFlightInfo?> {
        if (!isDashboardInForeground) return XiaomiResult.Success(null)
        if (!isConnected()) return recordFailure(XiaomiErrorCode.BLE_LINK_LOST, "NOT_CONNECTED")
        return when (val res = gatt.ping()) {
            is XiaomiResult.Success -> {
                synchronized(lock) { lastError = null }
                XiaomiResult.Success(res.value)
            }
            is XiaomiResult.Failure -> recordFailure(res.code, res.detail)
        }
    }

    private fun dispatchLoop(
        initial: XiaomiInFlightDispatch,
        initialNowMs: Long,
        initialForceUnlocked: Boolean,
    ): XiaomiResult<XiaomiSendOutcome> = scheduler.dispatchLoop(
        initial = initial,
        initialNowMs = initialNowMs,
        initialForceUnlocked = initialForceUnlocked,
        canDrain = { isSessionActive() && isConnected() },
        resolveNowMs = ::resolveCallbackNowMs,
        onDelivered = { seq, ts -> onFrameDelivered?.invoke(seq, ts) },
        onFailure = ::recordFailure,
        transmit = { frame, onAck ->
            val ciphertext = runCatching { crypto.encryptFrame(frame.payload) }.getOrNull()
            if (ciphertext == null) {
                XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "ENCRYPT_FAILED")
            } else {
                gatt.writeEncryptedFrame(frame.seq, ciphertext, onAck)
            }
        },
    )

    private fun resolveCallbackNowMs(fallbackNowMs: Long): Long =
        clockMs?.invoke() ?: synchronized(lock) { maxOf(lastObservedNowMs, fallbackNowMs) }

    private fun failAndDisconnect(code: XiaomiErrorCode, detail: String): XiaomiResult.Failure {
        synchronized(lock) { connected = false; authenticated = false; sessionActive = false; idleSinceMs = null }
        scheduler.resetAll()
        gatt.disconnectAndYield()
        return recordFailure(code, detail)
    }

    private fun recordFailure(code: XiaomiErrorCode, detail: String): XiaomiResult.Failure {
        synchronized(lock) {
            lastError = code
            if (code == XiaomiErrorCode.BLE_LINK_LOST ||
                code == XiaomiErrorCode.BLE_SESSION_HELD_BY_COMPANION ||
                code == XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED
            ) {
                connected = false; authenticated = false; idleSinceMs = null
            }
        }
        onTransportError?.invoke(code)
        return XiaomiResult.Failure(code, detail)
    }

    companion object {
        const val AUTO_YIELD_IDLE_MS: Long = 30_000L
        const val FORCE_UNLOCK_MS: Long = XiaomiTxScheduler.FORCE_UNLOCK_MS
        const val MAX_P0_QUEUE_SIZE: Int = XiaomiTxScheduler.MAX_P0_QUEUE_SIZE
        val PREPARE_RETRY_BACKOFF_MS: List<Long> = XiaomiTxScheduler.PREPARE_RETRY_BACKOFF_MS
    }
}
