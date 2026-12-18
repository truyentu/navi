package vn.navi.adapters.xiaomi

import java.security.MessageDigest

sealed class AuthKeyFilterResult {
    data class ValidCandidates(
        val keys: List<ByteArray>,
        val sawMaskedEntries: Boolean = false,
    ) : AuthKeyFilterResult()

    data class MaskedDetected(val maskedSamples: Int) : AuthKeyFilterResult()
    data object NoValidCandidates : AuthKeyFilterResult()
}

object XiaomiAuthKeyFilter {
    // Least-privilege bitmask (navigation data + offline app channel only).
    const val DEFAULT_LEAST_PRIVILEGE_CAPABILITY: UInt = 0x0000_0005u
    const val ALLOWED_LEAST_PRIVILEGE_MASK: UInt = 0x0000_00FFu
    private const val AUTH_KEY_HEX_LEN: Int = 32
    private const val SHA256_HEX_LEN: Int = 64

    private val KEY_VALUE_RE = Regex(
        """(?i)(?<![A-Za-z0-9_-])(?:(?:ble[_-]?|mi[_-]?|watch[_-]?)?auth[_-]?key|ble[_-]?key|token)(?![A-Za-z0-9_-])["']?\s*[:=]\s*(?:"([^"\r\n]+)"|'([^'\r\n]+)'|([^\s,;}\]"']+))""",
    )
    private val MASKED_TOKEN_RE = Regex(
        """(?i)(\*{2,}|•{2,}|●{2,}|<masked>|\[masked]|redacted|hidden|x{6,})""",
    )
    private val BARE_MASKED_KEY_RE = Regex("""^[0-9a-fA-F*•●xX:-]+$""")
    private val DATE_BANNER_RE = Regex("""\d{4}-\d{2}-\d{2}""")
    private val HEX_ONLY_RE = Regex("^[0-9a-fA-F]{32}$")

    fun extractCandidates(rawInputs: List<String>): AuthKeyFilterResult {
        val seenHex = LinkedHashSet<String>()
        val valid = mutableListOf<ByteArray>()
        var maskedCount = 0

        for (raw in rawInputs) {
            for (line in raw.lineSequence()) {
                val trimmed = line.trim()
                if (trimmed.isEmpty()) continue
                val matches = KEY_VALUE_RE.findAll(trimmed).toList()
                if (matches.isNotEmpty()) {
                    for (match in matches) {
                        val extracted = match.groupValues[1].ifEmpty {
                            match.groupValues[2].ifEmpty { match.groupValues[3] }
                        }.trim()
                        if (extracted.isEmpty()) continue
                        if (isMaskedCandidate(extracted)) {
                            maskedCount++
                        } else {
                            tryAddHexKey(extracted, seenHex, valid)
                        }
                    }
                } else if (!tryAddHexKey(trimmed, seenHex, valid)) {
                    if (isBareMaskedKey(trimmed)) {
                        maskedCount++
                    }
                }
            }
        }

        return when {
            valid.isNotEmpty() -> AuthKeyFilterResult.ValidCandidates(valid, sawMaskedEntries = maskedCount > 0)
            maskedCount > 0 -> AuthKeyFilterResult.MaskedDetected(maskedCount)
            else -> AuthKeyFilterResult.NoValidCandidates
        }
    }

    private fun isMaskedCandidate(value: String): Boolean =
        MASKED_TOKEN_RE.containsMatchIn(value) || value.contains('*')

    private fun isBareMaskedKey(value: String): Boolean {
        if (value.length < 8 || value.any { it.isWhitespace() } || !isMaskedCandidate(value)) return false
        if (value.contains("--") || DATE_BANNER_RE.containsMatchIn(value)) return false
        if (!BARE_MASKED_KEY_RE.matches(value)) return false
        var hexChars = 0
        for (ch in value) {
            if (ch in '0'..'9' || ch in 'a'..'f' || ch in 'A'..'F') hexChars++
        }
        return hexChars >= 4
    }

    private fun tryAddHexKey(raw: String, seenHex: MutableSet<String>, out: MutableList<ByteArray>): Boolean {
        val normalized = raw
            .removePrefix("0x")
            .removePrefix("0X")
            .replace("-", "")
            .replace(":", "")
            .replace(" ", "")
        if (!HEX_ONLY_RE.matches(normalized)) return false
        val lower = normalized.lowercase()
        if (seenHex.add(lower)) {
            out += decodeHex(lower)
        }
        return true
    }

    fun validateLeastPrivilegeCapability(capabilityMask: UInt): XiaomiResult<UInt> {
        if (capabilityMask == 0u || capabilityMask == UInt.MAX_VALUE) {
            return XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "LEAST_PRIVILEGE_CAPABILITY_REQUIRED")
        }
        if ((capabilityMask and ALLOWED_LEAST_PRIVILEGE_MASK.inv()) != 0u) {
            return XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "EXCESSIVE_CAPABILITY_BITS")
        }
        return XiaomiResult.Success(capabilityMask)
    }

    fun verifyOfflineRpkPackage(pkg: OfflineRpkPackage): XiaomiResult<Unit> {
        if (pkg.appId.isBlank() || pkg.bytes.isEmpty()) {
            return XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "EMPTY_RPK_PACKAGE")
        }
        val expected = pkg.expectedSha256Hex?.trim()?.lowercase() ?: return XiaomiResult.Success(Unit)
        if (expected.length != SHA256_HEX_LEN || !expected.all { it in '0'..'9' || it in 'a'..'f' }) {
            return XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "MALFORMED_EXPECTED_SHA256")
        }
        val actualBytes = MessageDigest.getInstance("SHA-256").digest(pkg.bytes)
        val expectedBytes = decodeHex(expected)
        return if (MessageDigest.isEqual(actualBytes, expectedBytes)) {
            XiaomiResult.Success(Unit)
        } else {
            XiaomiResult.Failure(XiaomiErrorCode.INVALID_BLE_INPUT, "RPK_SHA256_MISMATCH")
        }
    }

    fun isVersionAtLeast(installed: String, required: String): Boolean {
        val a = parseSemVer(installed)
        val b = parseSemVer(required)
        for (i in 0 until 3) {
            if (a[i] != b[i]) return a[i] > b[i]
        }
        return true
    }

    private fun parseSemVer(raw: String): IntArray {
        val cleaned = raw.trim().removePrefix("v").removePrefix("V").substringBefore('-')
        val parts = cleaned.split('.')
        return IntArray(3) { idx -> parts.getOrNull(idx)?.toIntOrNull()?.coerceAtLeast(0) ?: 0 }
    }

    private fun decodeHex(hex: String): ByteArray {
        require(hex.length % 2 == 0)
        return ByteArray(hex.length / 2) { i ->
            hex.substring(i * 2, i * 2 + 2).toInt(16).toByte()
        }
    }
}
