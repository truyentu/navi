import Foundation
import HuaweiWearEngineIos
import NaviCoreStub

public enum HuaweiAdapterErrorMapper {
    public static func map(_ error: Error, catalog: NaviErrorCatalog = .shared) -> LocalizedNaviError {
        if let bridgeErr = error as? WearEngineBridgeError {
            return catalog.resolve(rawCode: bridgeErr.catalogCode.rawValue)
        }
        return catalog.resolve(error: error)
    }

    public static func map(_ assessment: BgHealthAssessment, catalog: NaviErrorCatalog = .shared) -> LocalizedNaviError? {
        guard let code = assessment.suggestedCatalogCode else { return nil }
        return catalog.resolve(rawCode: code.rawValue)
    }
}

public protocol HuaweiUwpTxSourceProtocol: AnyObject {
    func pollNextTxFrame(nowMs: UInt64) -> TxPacket?
    func ackTxFrame(seq: UInt8, nowMs: UInt64)
    func handleWatchBytes(rawFrame: Data) throws -> WatchAction?
}

extension NaviCoreSession: HuaweiUwpTxSourceProtocol {}

public final class HuaweiUwpSessionBridge {
    private let lock = NSLock()
    private let coreSession: HuaweiUwpTxSourceProtocol
    private let wearBridge: WearEngineBridge
    private let healthMonitor: BgHealthMonitor
    private var lastNonCriticalPumpMs: UInt64 = 0
    private var deferredNonCritical: TxPacket?
    private var _pausedMapFrameDrops: Int = 0

    public var pausedMapFrameDrops: Int {
        lock.lock(); defer { lock.unlock() }; return _pausedMapFrameDrops
    }

    public init(
        coreSession: HuaweiUwpTxSourceProtocol,
        wearBridge: WearEngineBridge,
        healthMonitor: BgHealthMonitor
    ) {
        self.coreSession = coreSession
        self.wearBridge = wearBridge
        self.healthMonitor = healthMonitor
        self.wearBridge.onDecodedWatchBytes = { [weak self] raw in
            guard let self else { return }
            self.lock.lock()
            _ = try? self.coreSession.handleWatchBytes(rawFrame: raw)
            self.lock.unlock()
        }
    }

    @discardableResult
    public func pumpNextFrame(nowMs: UInt64) throws -> WearEngineSendOutcome? {
        let assessment = healthMonitor.latestAssessment
        let hz = max(0.5, assessment.recommendedP2pHz)
        let minIntervalMs = UInt64((1_000.0 / hz).rounded())

        let packetToSend: TxPacket? = {
            lock.lock(); defer { lock.unlock() }
            let withinCooldown = lastNonCriticalPumpMs > 0
                && nowMs >= lastNonCriticalPumpMs
                && (nowMs - lastNonCriticalPumpMs) < minIntervalMs

            if let pkt = coreSession.pollNextTxFrame(nowMs: nowMs) {
                if pkt.priority == .p0Critical {
                    return pkt
                }
                if pkt.priority == .p2PreemptibleMap && assessment.shouldPauseMapBitmapCache {
                    _pausedMapFrameDrops += 1
                    coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
                    if !withinCooldown, let deferred = deferredNonCritical {
                        deferredNonCritical = nil
                        return deferred
                    }
                    return nil
                }
                if withinCooldown {
                    if deferredNonCritical?.priority == .p1LatestTelemetry && pkt.priority == .p2PreemptibleMap {
                        return nil
                    }
                    deferredNonCritical = pkt
                    return nil
                }
                deferredNonCritical = nil
                return pkt
            }

            if !withinCooldown, let deferred = deferredNonCritical {
                if deferred.priority == .p2PreemptibleMap && assessment.shouldPauseMapBitmapCache {
                    deferredNonCritical = nil
                    _pausedMapFrameDrops += 1
                    coreSession.ackTxFrame(seq: deferred.seq, nowMs: nowMs)
                    return nil
                }
                deferredNonCritical = nil
                return deferred
            }
            return nil
        }()

        guard let pkt = packetToSend else { return nil }
        let isP0 = (pkt.priority == .p0Critical)
        let outcome = try wearBridge.sendUwpFrame(pkt.wireBytes, isCriticalP0: isP0, nowMs: nowMs)
        lock.lock()
        coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
        if !isP0 { lastNonCriticalPumpMs = nowMs }
        lock.unlock()
        return outcome
    }
}
