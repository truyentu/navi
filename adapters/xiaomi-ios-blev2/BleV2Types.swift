import Foundation

public struct BleV2Step2Outcome: Equatable, Sendable {
    public let matched: Bool
    public let matchedCandidateIdx: UInt32?
    public let sessionEncKey: Data?
    public let sessionDecKey: Data?

    public init(matched: Bool, matchedCandidateIdx: UInt32?, sessionEncKey: Data?, sessionDecKey: Data?) {
        self.matched = matched
        self.matchedCandidateIdx = matchedCandidateIdx
        self.sessionEncKey = sessionEncKey
        self.sessionDecKey = sessionDecKey
    }
}

public protocol BleV2CoreDelegate: AnyObject {
    func bleV2StartAuth(phoneNonce16: Data) throws -> Data
    func bleV2VerifyStep2Candidates(
        phoneNonce16: Data,
        watchNonce16: Data,
        watchHmac32: Data,
        candidateKeys: [Data]
    ) throws -> BleV2Step2Outcome
    func bleV2BuildStep3(leastPrivilegeCapability: UInt32, phoneName: String) throws -> Data
    func bleV2EncryptFrame(plaintext: Data) throws -> Data
    func bleV2DecryptFrame(ciphertext: Data) throws -> Data
    func bleV2ShouldYieldIdle(nowMs: UInt64) -> Bool
}

public enum BleV2ConnectionState: String, Equatable, Sendable {
    case disconnected, scanning, connecting, connected
    case step1Sent, step2Verified, authenticated, yieldedToCompanion, linkLost
}

public enum BleV2AdapterError: Error, Equatable, Sendable {
    case notConnected, notAuthenticated, invalidNonceLength, invalidHmacLength
    case authKeyRejected, invalidCapabilityMask, emptyPhoneName, emptyPayload
    case queueFull, sessionHeldByCompanion, linkLost
    case coreFailure(String)
}
