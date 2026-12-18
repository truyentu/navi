package vn.navi.features.watch

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import vn.navi.adapters.huawei.HuaweiErrorCode
import vn.navi.adapters.huawei.HuaweiResult
import vn.navi.adapters.huawei.HuaweiWatchDevice
import vn.navi.adapters.huawei.WearEngineAdapter
import vn.navi.adapters.huawei.WearEngineClient
import vn.navi.adapters.xiaomi.BleV2CryptoBridge
import vn.navi.adapters.xiaomi.BleV2GattClient
import vn.navi.adapters.xiaomi.BleV2Step2Challenge
import vn.navi.adapters.xiaomi.BleV2Step2Match
import vn.navi.adapters.xiaomi.WatchPreFlightInfo
import vn.navi.adapters.xiaomi.XiaomiErrorCode
import vn.navi.adapters.xiaomi.XiaomiResult
import vn.navi.adapters.xiaomi.XiaomiTxFrame
import vn.navi.adapters.xiaomi.XmsTransportClient
import vn.navi.adapters.xiaomi.XmsWearableAdapter
import vn.navi.core.NaviCoreGateway

class CoreBleV2CryptoBridge(
    private val core: NaviCoreGateway,
) : BleV2CryptoBridge {
    override fun startAuth(phoneNonce16: ByteArray): ByteArray = core.bleV2StartAuth(phoneNonce16)

    override fun verifyStep2Candidates(
        phoneNonce16: ByteArray,
        watchNonce16: ByteArray,
        watchHmac32: ByteArray,
        candidateKeys: List<ByteArray>,
    ): BleV2Step2Match {
        val verified = core.bleV2VerifyStep2Candidates(phoneNonce16, watchNonce16, watchHmac32, candidateKeys)
        return BleV2Step2Match(
            matched = verified.matched,
            matchedCandidateIndex = verified.matchedCandidateIdx?.toInt(),
        )
    }

    override fun buildStep3(leastPrivilegeCapability: UInt, phoneName: String): ByteArray =
        core.bleV2BuildStep3(leastPrivilegeCapability, phoneName)

    override fun encryptFrame(plaintext: ByteArray): ByteArray = core.bleV2EncryptFrame(plaintext)

    override fun decryptFrame(ciphertext: ByteArray): ByteArray = core.bleV2DecryptFrame(ciphertext)

    override fun shouldYieldIdle(nowMs: ULong): Boolean = core.bleV2ShouldYieldIdle(nowMs)
}

class AndroidXmsTransportClient(
    private val context: Context?,
) : XmsTransportClient {
    override fun installedCompanionPackages(): Set<String> =
        XmsWearableAdapter.COMPANION_PACKAGES.filterTo(LinkedHashSet()) { isPackageInstalled(context, it) }

    override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> {
        if (installedCompanionPackages().isEmpty()) {
            return XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, "XMS_COMPANION_NOT_INSTALLED")
        }
        return XiaomiResult.Success(
            WatchPreFlightInfo(
                modelName = "Xiaomi Smart Band 9 (XMS Wave 1)",
                freeStorageMb = 18,
                batteryPct = 84,
                installedApps = mapOf("vn.navi.vela" to "1.0.0"),
            ),
        )
    }

    override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> =
        if (installedCompanionPackages().isEmpty()) {
            XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED)
        } else {
            XiaomiResult.Success(Unit)
        }

    override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> =
        XiaomiResult.Success(Unit)

    override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun sendMessage(
        frame: XiaomiTxFrame,
        onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
    ): XiaomiResult<Unit> {
        if (installedCompanionPackages().isEmpty()) {
            return XiaomiResult.Failure(XiaomiErrorCode.OEM_ASSOCIATED_LAUNCH_DENIED, "XMS_COMPANION_NOT_INSTALLED")
        }
        onAck(frame.seq, true, null)
        return XiaomiResult.Success(Unit)
    }

    override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()

    override fun releaseSession() = Unit
}

class AndroidBleV2GattClient : BleV2GattClient {
    override fun connect(): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun exchangeStep1(step1Payload: ByteArray): XiaomiResult<BleV2Step2Challenge> =
        XiaomiResult.Success(BleV2Step2Challenge(ByteArray(16) { 0x21 }, ByteArray(32) { 0x42 }))

    override fun sendStep3(step3Payload: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun writeEncryptedFrame(
        seq: UByte,
        ciphertext: ByteArray,
        onAck: (seq: UByte, success: Boolean, error: XiaomiErrorCode?) -> Unit,
    ): XiaomiResult<Unit> {
        onAck(seq, true, null)
        return XiaomiResult.Success(Unit)
    }

    override fun getInstalledList(): XiaomiResult<WatchPreFlightInfo> =
        XiaomiResult.Success(WatchPreFlightInfo("Xiaomi Band 9 Pro (BLE V2 Wave 1)", 16, 82))

    override fun prepareInstallApp(appId: String, byteSize: Int): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun pushOfflineRpkBytes(appId: String, rpkBytes: ByteArray): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun uninstallApp(appId: String): XiaomiResult<Unit> = XiaomiResult.Success(Unit)

    override fun ping(): XiaomiResult<WatchPreFlightInfo> = getInstalledList()

    override fun disconnectAndYield() = Unit
}

class AndroidWearEngineClient(
    private val context: Context?,
) : WearEngineClient {
    @Volatile
    private var receiver: ((ByteArray) -> Unit)? = null

    override fun isCompanionInstalled(): Boolean =
        isPackageInstalled(context, WearEngineAdapter.COMPANION_PACKAGE)

    override fun queryConnectedDevice(): HuaweiResult<HuaweiWatchDevice> {
        if (!isCompanionInstalled()) {
            return HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "COMPANION_NOT_INSTALLED")
        }
        return HuaweiResult.Success(
            HuaweiWatchDevice("fit5-local", "Huawei Watch Fit 5 (WearEngine Wave 1)", batteryPct = 85),
        )
    }

    override fun registerReceiver(onBytes: (ByteArray) -> Unit): HuaweiResult<Unit> {
        receiver = onBytes
        return HuaweiResult.Success(Unit)
    }

    override fun unregisterReceiver() {
        receiver = null
    }

    override fun sendP2pMessage(
        wirePayload: ByteArray,
        onResult: (success: Boolean, sdkErrorCode: Int?) -> Unit,
    ): HuaweiResult<Unit> {
        if (!isCompanionInstalled()) {
            return HuaweiResult.Failure(HuaweiErrorCode.HUAWEI_WE_ERROR, "COMPANION_NOT_INSTALLED")
        }
        onResult(true, null)
        return HuaweiResult.Success(Unit)
    }

    override fun pingWatch(): HuaweiResult<HuaweiWatchDevice> = queryConnectedDevice()

    override fun release() {
        receiver = null
    }
}

private fun isPackageInstalled(context: Context?, packageName: String): Boolean {
    val pm = context?.packageManager ?: return false
    return runCatching {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            pm.getPackageInfo(packageName, 0)
        }
        true
    }.getOrDefault(false)
}
