// Deterministic Kotlin session stub matching frozen contracts/uniffi/navi_core.udl (M0-U4).
// Enables AG-4 (Android Compose) development on Day 1 without waiting for Rust AAR.

package vn.navi.core.mock

import java.text.Normalizer

private fun mockCrc8(data: ByteArray, length: Int = data.size): Byte {
    var crc = 0
    for (i in 0 until length) {
        crc = crc xor (data[i].toInt() and 0xFF)
        repeat(8) { crc = if ((crc and 0x80) != 0) ((crc shl 1) xor 0x07) and 0xFF else (crc shl 1) and 0xFF }
    }
    return crc.toByte()
}

private fun truncateUtf8(text: String, maxBytes: Int): ByteArray {
    val raw = text.toByteArray(Charsets.UTF_8)
    if (raw.size <= maxBytes) return raw
    var end = maxOf(0, maxBytes)
    while (end > 0 && (raw[end].toInt() and 0xC0) == 0x80) end--
    return raw.copyOf(end)
}

fun encodeUwpFrame(frame: UwpFrame): ByteArray {
    if (frame.msgType.toInt() !in 1..6) throw NaviError.InvalidUwpFrame()
    val body = byteArrayOf(0xA1.toByte(), frame.msgType.toByte(), frame.seq.toByte(), frame.flags.toByte()) + frame.payload
    return body + byteArrayOf(mockCrc8(body))
}

fun decodeUwpFrame(raw: ByteArray): UwpFrame {
    if (raw.size < 5 || (raw[0].toInt() and 0xFF) != 0xA1 || (raw[1].toInt() and 0xFF) !in 1..6) throw NaviError.InvalidUwpFrame()
    if (mockCrc8(raw, raw.size - 1) != raw.last()) throw NaviError.InvalidUwpFrame()
    return UwpFrame(raw[1].toUByte(), raw[2].toUByte(), raw[3].toUByte(), raw.copyOfRange(4, raw.size - 1))
}

fun parseShareLink(rawUrl: String): List<GeoPoint> {
    if (!rawUrl.contains("http") && !rawUrl.startsWith("geo:")) throw NaviError.RouteNoPath()
    return listOf(GeoPoint(10.7769, 106.7009), GeoPoint(10.8712, 106.7689))
}

fun normalizeVnQuery(rawQuery: String): String {
    val folded = rawQuery.replace('đ', 'd').replace('Đ', 'D')
    return Normalizer.normalize(folded, Normalizer.Form.NFD).replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").lowercase().trim()
}

class NaviCoreSession(config: SessionConfig) {
    private var deviceToken: String = config.deviceToken
    private var state: TripState = TripState.IDLE
    private var tripId: UShort = 0u
    private var seq: UByte = 0u
    private var lastSampleMs: ULong = 0u
    private var lastEndMs: ULong = 0u
    private var idlePendingYield: Boolean = false
    private var watchDetached: Boolean = false
    private var lastLat: Double = 10.7769
    private var lastLon: Double = 106.7009
    private val txQueue = ArrayDeque<TxPacket>()
    private val pins = mutableListOf<PersonalPinInput>()
    private var haptic = HapticSettings(HapticPreset.FULL, true, true, true, true, true, 2u, 15u)

    init { if (!config.deviceProfileJson.contains("model_id")) throw NaviError.InvalidDeviceProfile() }
    fun setDeviceToken(deviceToken: String) { this.deviceToken = deviceToken }
    fun loadDeviceProfile(deviceProfileJson: String) { if (!deviceProfileJson.contains("model_id")) throw NaviError.InvalidDeviceProfile() }
    fun mountOfflinePack(packPath: String) { if (packPath.isEmpty()) throw NaviError.OfflinePackCorrupt() }

    fun planRoute(req: RouteRequest): RoutePlanResult {
        val step = RouteStep(3u, 0u, 180u, "189/11 Hoàng Cầm, Thủ Đức", req.destination)
        val reg = RegulationNotice("P131B_ODD_EVEN", 2u, "Cấm đỗ xe ngày lẻ theo biển P.131b", true)
        return RoutePlanResult(listOf(RouteCandidate(0u, 6400u, 920u, "_p~iF~ps|U_ulLnnqC", listOf(step), false, 0u, false, listOf(reg))), false)
    }

    fun startTrip(routeIndex: UInt): UShort {
        if (routeIndex > 2u) throw NaviError.RouteNoPath()
        tripId = (tripId + 1u).toUShort(); if (tripId == 0.toUShort()) tripId = 1u; state = TripState.NAVIGATING; watchDetached = false; idlePendingYield = false
        return tripId
    }

    fun stopTrip() { state = TripState.IDLE; lastEndMs = lastSampleMs; idlePendingYield = true; txQueue.clear() }
    fun startFreeRide(): UShort { tripId = (tripId + 1u).toUShort(); if (tripId == 0.toUShort()) tripId = 1u; state = TripState.NAVIGATING; watchDetached = false; idlePendingYield = false; return tripId }
    fun setHapticSettings(settings: HapticSettings) { this.haptic = settings }
    fun addPersonalPin(pin: PersonalPinInput) { pins.add(pin) }

    fun getTripSnapshot(): TripSnapshot = TripSnapshot(
        state, tripId, lastLat, lastLon, 90u, if (state == TripState.NAVIGATING) 360u else 0u,
        50u, true, 2u, 240u, 0x41u, 3u, 180u, 12u, 48u, "189/11 Hoàng Cầm, Thủ Đức", watchDetached,
    )

    fun pushSensorSample(sample: SensorSample) {
        lastLat = sample.lat; lastLon = sample.lon; lastSampleMs = sample.timestampMs
        if (state != TripState.NAVIGATING) return
        seq = (seq + 1u).toUByte()
        val spd = ((sample.dopplerSpeedMps ?: 0f) * 36f).toInt().coerceIn(0, 65535)
        val st = truncateUtf8("189/11 Hoàng Cầm, Thủ Đức", 33)
        val tid = tripId.toInt()
        val payload = byteArrayOf(
            (tid and 0xFF).toByte(), ((tid shr 8) and 0xFF).toByte(), 0xE8.toByte(), 0x03,
            (spd and 0xFF).toByte(), ((spd shr 8) and 0xFF).toByte(), 50, 0, 0, 0, 3, 0,
            180.toByte(), 0, 0, 0, 12, 0, 48, 0, 90, 0, 0, 6, 0x41, st.size.toByte(),
        ) + st
        txQueue.removeAll { it.priority == TxPriority.P1_LATEST_TELEMETRY }
        txQueue.addLast(TxPacket(TxPriority.P1_LATEST_TELEMETRY, seq, encodeUwpFrame(UwpFrame(2u, seq, 0x81u, payload))))
    }

    fun pushIncomingCall(call: CallAlertInput) {
        seq = (seq + 1u).toUByte()
        val flags = ((if (call.isRinging) 1 else 0) or (if (call.isEnded) 2 else 0) or (if (call.isVideoCall) 4 else 0)).toUByte()
        val name = truncateUtf8(call.callerName, 47); val cid = call.callId.toInt()
        val payload = byteArrayOf((cid and 0xFF).toByte(), ((cid shr 8) and 0xFF).toByte(), call.appId.toByte(), name.size.toByte()) + name
        txQueue.addFirst(TxPacket(TxPriority.P0_CRITICAL, seq, encodeUwpFrame(UwpFrame(6u, seq, flags, payload))))
    }

    fun checkRouteRegulations(polyline6: String, epochSec: Long): List<RegulationNotice> =
        if (polyline6.isEmpty()) emptyList() else listOf(RegulationNotice("P131B_ODD_EVEN", 2u, "Kiểm tra cục bộ quy định chẵn lẻ", (epochSec % 2L) == 0L))

    fun handleWatchBytes(rawFrame: ByteArray): WatchAction? {
        val f = decodeUwpFrame(rawFrame)
        if (f.msgType != 5.toUByte()) return null
        if (f.payload.size != 9) throw NaviError.InvalidUwpFrame()
        val p = f.payload; val ev = p[2].toUByte()
        val tid = ((p[0].toInt() and 0xFF) or ((p[1].toInt() and 0xFF) shl 8)).toUShort()
        if (ev == 9.toUByte()) watchDetached = true else if (ev == 10.toUByte()) watchDetached = false
        val p1 = ((p[3].toInt() and 0xFF) or ((p[4].toInt() and 0xFF) shl 8)).toUShort()
        val p2 = ((p[5].toInt() and 0xFF) or ((p[6].toInt() and 0xFF) shl 8)).toUShort()
        return WatchAction(tid, ev, p1, p2, p[7].toUByte(), p[8].toUByte())
    }

    fun pollNextTxFrame(nowMs: ULong): TxPacket? = if (state == TripState.IDLE && txQueue.isEmpty()) null else txQueue.removeFirstOrNull()
    fun ackTxFrame(seq: UByte, nowMs: ULong) { if (state == TripState.IDLE) { lastEndMs = nowMs; idlePendingYield = true } }

    fun packVectorFrame(scaleCm: UShort, polyline6: String): ByteArray {
        if (scaleCm == 0.toUShort() || polyline6.isEmpty()) throw NaviError.InvalidUwpFrame()
        seq = (seq + 1u).toUByte(); val s = scaleCm.toInt()
        return encodeUwpFrame(UwpFrame(3u, seq, 1u, byteArrayOf((s and 0xFF).toByte(), ((s shr 8) and 0xFF).toByte(), 0, 0, 0, 0, 1, 0, 0, 0, 20)))
    }

    fun packMicroBitmap(tripId: UShort, bitmapId: UByte, width: UByte, height: UByte, pngBytes: ByteArray): List<ByteArray> {
        if (pngBytes.isEmpty() || width == 0.toUByte() || height == 0.toUByte()) throw NaviError.InvalidUwpFrame()
        val total = (pngBytes.size + 679) / 680
        if (total > 255) throw NaviError.InvalidUwpFrame()
        val tid = tripId.toInt()
        return (0 until total).map { idx ->
            seq = (seq + 1u).toUByte()
            val start = idx * 680; val end = minOf(pngBytes.size, start + 680)
            val payload = byteArrayOf((tid and 0xFF).toByte(), ((tid shr 8) and 0xFF).toByte(), bitmapId.toByte(), idx.toByte(), total.toByte(), width.toByte(), height.toByte(), 2) + pngBytes.copyOfRange(start, end)
            encodeUwpFrame(UwpFrame(4u, seq, 0u, payload))
        }
    }

    fun bleV2StartAuth(phoneNonce16: ByteArray): ByteArray {
        if (phoneNonce16.size != 16) throw NaviError.InvalidBleInput(); return byteArrayOf(0x01, 0x00) + phoneNonce16
    }

    fun bleV2VerifyStep2Candidates(phoneNonce16: ByteArray, watchNonce16: ByteArray, watchHmac32: ByteArray, candidateKeys: List<ByteArray>): BleV2Step2Verification {
        if (phoneNonce16.size != 16 || watchNonce16.size != 16 || watchHmac32.size != 32) throw NaviError.InvalidBleInput()
        if (candidateKeys.isEmpty()) return BleV2Step2Verification(false, null, null, null)
        return BleV2Step2Verification(true, 0u, ByteArray(16) { 0x11 }, ByteArray(16) { 0x22 })
    }

    fun bleV2BuildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray {
        if (leastPrivilegeCapability == 0u || leastPrivilegeCapability.inv() == 0u || phoneName.isEmpty()) throw NaviError.InvalidBleInput()
        return byteArrayOf(0x03, (leastPrivilegeCapability and 0xFFu).toByte()) + truncateUtf8(phoneName, 16)
    }

    fun bleV2EncryptFrame(plaintext: ByteArray): ByteArray { if (plaintext.isEmpty()) throw NaviError.InvalidBleInput(); return plaintext }
    fun bleV2DecryptFrame(ciphertext: ByteArray): ByteArray { if (ciphertext.isEmpty()) throw NaviError.InvalidBleInput(); return ciphertext }

    fun bleV2ShouldYieldIdle(nowMs: ULong): Boolean {
        if (state != TripState.IDLE || !idlePendingYield) return false
        if (lastEndMs == 0uL) { lastEndMs = nowMs; return false }
        return nowMs >= lastEndMs && (nowMs - lastEndMs) >= 30_000uL
    }
}
