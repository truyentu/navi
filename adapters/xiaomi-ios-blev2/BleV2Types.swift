import CoreBluetooth
import Foundation

public enum BleV2Constants {
    public static let serviceUUID = CBUUID(string: "FE95")
    public static let txWriteCharacteristicUUID = CBUUID(string: "005E")
    public static let rxNotifyCharacteristicUUID = CBUUID(string: "005F")
    public static let restorationIdentifier = "vn.navi.xiaomi.blev2.central"
    public static let defaultChunkBytes = 244
    public static let defaultLeastPrivilegeCapability: UInt32 = 0x0000_0003
    public static let linkLossTimeoutMs: UInt64 = 10_000
    public static let maxPendingChunks = 64
}

public protocol BleCentralClientProtocol: AnyObject {
    var isBluetoothPoweredOn: Bool { get }
    var restorationIdentifier: String { get }
    var connectedPeripheralId: UUID? { get }
    var maxWriteValueLength: Int { get }
    var canWriteWithoutResponse: Bool { get }
    var isConnectionAsync: Bool { get }

    var onDidDiscoverPeripheral: ((UUID, String?, Int) -> Void)? { get set }
    var onDidBecomeReady: ((UUID) -> Void)? { get set }
    var onDidReceiveNotify005F: ((Data) -> Void)? { get set }
    var onDidCompleteWrite005E: ((Int, Error?) -> Void)? { get set }
    var onReadyToWrite005E: (() -> Void)? { get set }
    var onDidRestorePeripherals: (([UUID]) -> Void)? { get set }
    var onDidDisconnect: ((UUID, Error?) -> Void)? { get set }

    func startScanningForFE95()
    func connect(peripheralId: UUID) throws
    func writeChunkTo005E(_ chunk: Data) throws
    func cancelPeripheralConnection(peripheralId: UUID)
}

public extension BleCentralClientProtocol {
    var canWriteWithoutResponse: Bool { true }
    var isConnectionAsync: Bool { false }
}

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
