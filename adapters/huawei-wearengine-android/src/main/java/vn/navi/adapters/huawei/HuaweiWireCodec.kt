package vn.navi.adapters.huawei

import java.util.Base64

internal object HuaweiWireCodec {
    const val MAX_WIRE_BYTES: Int = 1_024
    const val SDK_ERR_SECURITY_DENIED: Int = 5
    const val SDK_ERR_NO_DEVICE_OR_DISCONNECTED: Int = 7
    const val SDK_ERR_WEARENGINE_GENERIC: Int = 9
    const val SDK_ERR_UPDATING_STUCK: Int = 206

    fun encodeOutboundPayload(
        encoding: HuaweiPayloadEncoding,
        raw: ByteArray,
    ): HuaweiResult<ByteArray> {
        if (raw.isEmpty()) return HuaweiResult.Failure(HuaweiErrorCode.INVALID_UWP_FRAME, "EMPTY_PAYLOAD")
        return when (encoding) {
            HuaweiPayloadEncoding.BASE64_WRAP -> {
                val encoded = Base64.getEncoder().encode(raw)
                if (encoded.size > MAX_WIRE_BYTES) {
                    HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "BASE64_PAYLOAD_EXCEEDS_1KB")
                } else {
                    HuaweiResult.Success(encoded)
                }
            }
            HuaweiPayloadEncoding.RAW_BINARY -> {
                if (raw.size > MAX_WIRE_BYTES) {
                    HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "RAW_PAYLOAD_EXCEEDS_1KB")
                } else {
                    HuaweiResult.Success(raw)
                }
            }
        }
    }

    fun decodeInboundPayload(
        encoding: HuaweiPayloadEncoding,
        inbound: ByteArray,
        onInvalid: (HuaweiErrorCode, String) -> Unit,
    ): ByteArray? {
        if (inbound.isEmpty()) {
            onInvalid(HuaweiErrorCode.INVALID_UWP_FRAME, "EMPTY_INBOUND")
            return null
        }
        return when (encoding) {
            HuaweiPayloadEncoding.RAW_BINARY -> inbound
            HuaweiPayloadEncoding.BASE64_WRAP -> {
                val trimmed = String(inbound, Charsets.UTF_8).trim()
                if (trimmed.isEmpty()) {
                    onInvalid(HuaweiErrorCode.INVALID_UWP_FRAME, "BLANK_BASE64_FRAME")
                    return null
                }
                val decoded = runCatching { Base64.getDecoder().decode(trimmed) }.getOrNull()
                if (decoded == null || decoded.isEmpty()) {
                    onInvalid(HuaweiErrorCode.INVALID_UWP_FRAME, "MALFORMED_BASE64_FRAME")
                    null
                } else {
                    decoded
                }
            }
        }
    }

    fun mapSdkErrorCode(sdkCode: Int?): HuaweiErrorCode = when (sdkCode) {
        SDK_ERR_UPDATING_STUCK -> HuaweiErrorCode.HUAWEI_UPDATING_STUCK
        SDK_ERR_SECURITY_DENIED -> HuaweiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED
        SDK_ERR_NO_DEVICE_OR_DISCONNECTED -> HuaweiErrorCode.BLE_LINK_LOST
        else -> HuaweiErrorCode.HUAWEI_WE_ERROR
    }
}
