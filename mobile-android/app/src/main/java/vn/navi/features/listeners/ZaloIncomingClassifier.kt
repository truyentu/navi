package vn.navi.features.listeners

import java.util.concurrent.atomic.AtomicInteger
import vn.navi.core.NaviCoreGateway
import vn.navi.core.mock.CallAlertInput
import vn.navi.core.mock.TripState

sealed class ZaloCallDecision {
    data class IncomingRinging(val alert: CallAlertInput) : ZaloCallDecision()
    data class Ignored(val reason: String) : ZaloCallDecision()
}

class ZaloIncomingClassifier {
    private val callSeq = AtomicInteger(0)

    fun classify(snapshot: NotificationSnapshot): ZaloCallDecision {
        if (snapshot.packageName != NotificationSnapshot.ZALO_PACKAGE) {
            return ZaloCallDecision.Ignored("FOREIGN_PACKAGE")
        }
        if (snapshot.usesChronometer) {
            return ZaloCallDecision.Ignored("CHRONOMETER_ACTIVE_CALL")
        }
        val bodyFolded = NotificationSnapshot.foldVn(
            listOfNotNull(snapshot.text, snapshot.subText).joinToString(" "),
        )
        val hasCallContext = snapshot.category == NotificationSnapshot.CATEGORY_CALL ||
            snapshot.hasCallStyleHints ||
            ((snapshot.flags and NotificationSnapshot.FLAG_ONGOING_EVENT) != 0 &&
                CALL_BODY_CUES.any { bodyFolded.contains(it) })
        if (!hasCallContext) {
            return ZaloCallDecision.Ignored("NOT_A_CALL_NOTIFICATION")
        }
        if (OUTGOING_OR_ENDED_PATTERNS.any { bodyFolded.contains(it) }) {
            return ZaloCallDecision.Ignored("OUTGOING_OR_ACTIVE_TEXT")
        }

        val foldedActions = snapshot.actionTitles.map { NotificationSnapshot.foldVn(it) }
        val acceptIndices = foldedActions.indices.filter { idx ->
            ACCEPT_TOKENS.any { foldedActions[idx].contains(it) }
        }
        val declineIndices = foldedActions.indices.filter { idx ->
            DECLINE_TOKENS.any { foldedActions[idx].contains(it) }
        }
        val hasDistinctPair = acceptIndices.any { a -> declineIndices.any { d -> a != d } }
        if (!hasDistinctPair) {
            return ZaloCallDecision.Ignored("MISSING_ACCEPT_AND_DECLINE_ACTIONS")
        }

        val nextId = ((callSeq.incrementAndGet() - 1) % 65_535) + 1
        val caller = truncateUtf8Safe(snapshot.title?.trim().orEmpty().ifBlank { "Zalo" }, MAX_CALLER_UTF8_BYTES)
        val isVideo = bodyFolded.contains("video")
        return ZaloCallDecision.IncomingRinging(
            CallAlertInput(
                callId = nextId.toUShort(),
                appId = ZALO_APP_ID,
                callerName = caller,
                isRinging = true,
                isEnded = false,
                isVideoCall = isVideo,
            ),
        )
    }

    private fun truncateUtf8Safe(text: String, maxBytes: Int): String {
        val raw = text.toByteArray(Charsets.UTF_8)
        if (raw.size <= maxBytes) return text
        var end = maxBytes
        while (end > 0 && (raw[end].toInt() and 0xC0) == 0x80) end--
        return String(raw, 0, end, Charsets.UTF_8)
    }

    companion object {
        const val ZALO_APP_ID: UByte = 1u
        const val MAX_CALLER_UTF8_BYTES: Int = 47

        private val ACCEPT_TOKENS = listOf("nghe", "tra loi", "chap nhan", "answer", "accept")
        private val DECLINE_TOKENS = listOf("tu choi", "huy", "decline", "reject", "dismiss")
        private val CALL_BODY_CUES = listOf("cuoc goi", "call", "goi den", "goi thoai", "goi video")
        private val OUTGOING_OR_ENDED_PATTERNS = listOf(
            "dang goi",
            "calling",
            "cuoc goi di",
            "dang tro chuyen",
            "in call",
            "ongoing call",
            "da ket thuc",
            "cuoc goi nho",
            "missed call",
        )
    }
}

class ZaloCallAlertBridge(
    private val classifier: ZaloIncomingClassifier,
    private val core: NaviCoreGateway,
    private val onlyWhenNavigating: Boolean = false,
    private val onCallEnqueued: (CallAlertInput) -> Unit = {},
) {
    private data class ActiveEntry(val alert: CallAlertInput, val updatedAtMs: Long)

    private val lock = Any()
    private val activeRinging = LinkedHashMap<String, ActiveEntry>()

    fun onNotificationPosted(snapshot: NotificationSnapshot, nowMs: Long): CallAlertInput? {
        if (onlyWhenNavigating && core.getTripSnapshot().state != TripState.NAVIGATING) {
            synchronized(lock) { activeRinging.clear() }
            return null
        }
        val emitted = synchronized(lock) {
            evictExpiredLocked(nowMs)
            when (val decision = classifier.classify(snapshot)) {
                is ZaloCallDecision.IncomingRinging -> {
                    val existing = activeRinging[snapshot.key]?.alert
                    val alert = if (existing != null) decision.alert.copy(callId = existing.callId) else decision.alert
                    if (activeRinging.size >= MAX_ACTIVE_RINGING && !activeRinging.containsKey(snapshot.key)) {
                        activeRinging.keys.firstOrNull()?.let { activeRinging.remove(it) }
                    }
                    activeRinging[snapshot.key] = ActiveEntry(alert, nowMs)
                    alert
                }
                is ZaloCallDecision.Ignored -> {
                    val prev = activeRinging.remove(snapshot.key)?.alert ?: return@synchronized null
                    prev.copy(isRinging = false, isEnded = true)
                }
            }
        } ?: return null
        if (!pushCallRespectingNavState(emitted)) return null
        onCallEnqueued(emitted)
        return emitted
    }

    fun onNotificationRemoved(notificationKey: String, nowMs: Long): CallAlertInput? {
        if (onlyWhenNavigating && core.getTripSnapshot().state != TripState.NAVIGATING) {
            synchronized(lock) { activeRinging.clear() }
            return null
        }
        val ended = synchronized(lock) {
            evictExpiredLocked(nowMs)
            val prev = activeRinging.remove(notificationKey)?.alert ?: return@synchronized null
            prev.copy(isRinging = false, isEnded = true)
        } ?: return null
        if (!pushCallRespectingNavState(ended)) return null
        onCallEnqueued(ended)
        return ended
    }

    private fun pushCallRespectingNavState(alert: CallAlertInput): Boolean {
        if (!onlyWhenNavigating) {
            core.pushIncomingCall(alert)
            return true
        }
        if (core.pushIncomingCallIfNavigating(alert)) return true
        synchronized(lock) { activeRinging.clear() }
        return false
    }

    fun clearActiveCalls() = synchronized(lock) {
        activeRinging.clear()
    }

    private fun evictExpiredLocked(nowMs: Long) {
        val it = activeRinging.entries.iterator()
        while (it.hasNext()) {
            val entry = it.next()
            if (nowMs >= entry.value.updatedAtMs && (nowMs - entry.value.updatedAtMs) > ACTIVE_RINGING_TTL_MS) {
                it.remove()
            }
        }
    }

    companion object {
        private const val ACTIVE_RINGING_TTL_MS: Long = 120_000L
        private const val MAX_ACTIVE_RINGING: Int = 32
    }
}
