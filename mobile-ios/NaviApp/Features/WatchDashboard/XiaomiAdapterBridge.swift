import Foundation
import NaviCoreStub
import XiaomiIosBleV2

// Thin isolation bridge delegating all BLE V2 crypto, handshake & Auto-Yield policy to NaviCoreSession.
public final class NaviCoreBleV2Delegate: BleV2CoreDelegate {
    private let session: NaviCoreSession

    public init(session: NaviCoreSession) {
        self.session = session
    }

    public func bleV2StartAuth(phoneNonce16: Data) throws -> Data {
        try session.bleV2StartAuth(phoneNonce16: phoneNonce16)
    }

    public func bleV2VerifyStep2Candidates(
        phoneNonce16: Data,
        watchNonce16: Data,
        watchHmac32: Data,
        candidateKeys: [Data]
    ) throws -> BleV2Step2Outcome {
        let verified = try session.bleV2VerifyStep2Candidates(
            phoneNonce16: phoneNonce16,
            watchNonce16: watchNonce16,
            watchHmac32: watchHmac32,
            candidateKeys: candidateKeys
        )
        return BleV2Step2Outcome(
            matched: verified.matched,
            matchedCandidateIdx: verified.matchedCandidateIdx,
            sessionEncKey: verified.sessionEncKey,
            sessionDecKey: verified.sessionDecKey
        )
    }

    public func bleV2BuildStep3(leastPrivilegeCapability: UInt32, phoneName: String) throws -> Data {
        try session.bleV2BuildStep3(
            leastPrivilegeCapability: leastPrivilegeCapability,
            phoneName: phoneName
        )
    }

    public func bleV2EncryptFrame(plaintext: Data) throws -> Data {
        try session.bleV2EncryptFrame(plaintext: plaintext)
    }

    public func bleV2DecryptFrame(ciphertext: Data) throws -> Data {
        try session.bleV2DecryptFrame(ciphertext: ciphertext)
    }

    public func bleV2ShouldYieldIdle(nowMs: UInt64) -> Bool {
        session.bleV2ShouldYieldIdle(nowMs: nowMs)
    }
}

public enum XiaomiAdapterErrorMapper {
    public static func map(_ error: Error, catalog: NaviErrorCatalog = .shared) -> LocalizedNaviError {
        if let bleErr = error as? BleV2AdapterError {
            switch bleErr {
            case .authKeyRejected:
                return catalog.resolve(.bleAuthKeyRejected)
            case .invalidNonceLength, .invalidHmacLength, .invalidCapabilityMask, .emptyPhoneName, .emptyPayload:
                return catalog.resolve(.invalidBleInput)
            case .queueFull:
                return catalog.resolve(.bleQueueFull)
            case .sessionHeldByCompanion:
                return catalog.resolve(.bleSessionHeldByCompanion)
            case .notConnected, .notAuthenticated, .linkLost, .coreFailure:
                return catalog.resolve(.bleLinkLost)
            }
        }
        if let sqlErr = error as? MiFitnessSqliteError {
            switch sqlErr {
            case .authKeyMasked:
                return catalog.resolve(.bleAuthKeyMasked)
            case .missingManifestSqlite, .missingWalCompanion, .missingShmCompanion,
                 .invalidSqliteHeader, .securityScopeDenied, .copyFailed,
                 .sqliteOpenFailed, .noCandidateKeysFound:
                return catalog.resolve(.bleAuthKeyRejected)
            }
        }
        if let rpkErr = error as? RpkOfflineInstallError {
            switch rpkErr {
            case .watchBatteryLow:
                return catalog.resolve(.watchBatteryLow)
            case .watchStorageLow:
                return catalog.resolve(.watchStorageLow)
            case .prepareTimeout:
                return catalog.resolve(.bleInstallPrepareTimeout)
            case .uninstallFailed, .invalidPackageId:
                return catalog.resolve(.watchUninstallFailed)
            case .remoteDownloadForbidden, .embeddedAssetMissing, .checksumMismatch:
                return catalog.resolve(.offlinePackCorrupt)
            }
        }
        return catalog.resolve(error: error)
    }
}
