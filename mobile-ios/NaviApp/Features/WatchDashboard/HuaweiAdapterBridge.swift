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
    private let nowMsProvider: () -> UInt64
    private var lastNonCriticalPumpMs: UInt64 = 0
    private var deferredNonCritical: TxPacket?
    private var _pausedMapFrameDrops = 0

    public var pausedMapFrameDrops: Int {
        lock.lock(); defer { lock.unlock() }; return _pausedMapFrameDrops
    }

    public init(
        coreSession: HuaweiUwpTxSourceProtocol,
        wearBridge: WearEngineBridge,
        healthMonitor: BgHealthMonitor,
        nowMsProvider: @escaping () -> UInt64 = WearEngineBridge.monotonicNowMs
    ) {
        self.coreSession = coreSession
        self.wearBridge = wearBridge
        self.healthMonitor = healthMonitor
        self.nowMsProvider = nowMsProvider

        self.wearBridge.onDecodedWatchBytes = { [weak self] raw in
            guard let self else { return }
            self.healthMonitor.recordPeerHeartbeat(nowMs: self.nowMsProvider())
            self.lock.lock()
            _ = try? self.coreSession.handleWatchBytes(rawFrame: raw)
            self.lock.unlock()
        }
        self.wearBridge.onSendSucceeded = { [weak self] in
            guard let self else { return }
            self.healthMonitor.recordPeerHeartbeat(nowMs: self.nowMsProvider())
        }
    }

    @discardableResult
    public func pumpNextFrame(nowMs: UInt64) throws -> WearEngineSendOutcome? {
        let assessment = healthMonitor.latestAssessment
        let hz = max(0.5, assessment.recommendedP2pHz)
        let minIntervalMs = UInt64((1_000.0 / hz).rounded())

        let selection: (TxPacket, UInt64)? = { () -> (TxPacket, UInt64)? in
            lock.lock(); defer { lock.unlock() }
            if let deferred = deferredNonCritical,
               deferred.priority == .p2PreemptibleMap,
               assessment.shouldPauseMapBitmapCache {
                deferredNonCritical = nil
                _pausedMapFrameDrops += 1
                coreSession.ackTxFrame(seq: deferred.seq, nowMs: nowMs)
            }

            let withinCooldown = lastNonCriticalPumpMs > 0
                && (nowMs < lastNonCriticalPumpMs || (nowMs - lastNonCriticalPumpMs) < minIntervalMs)

            func commitNonCritical(_ pkt: TxPacket) -> (TxPacket, UInt64) {
                let prev = lastNonCriticalPumpMs
                lastNonCriticalPumpMs = max(lastNonCriticalPumpMs, nowMs)
                return (pkt, prev)
            }

            if let pkt = coreSession.pollNextTxFrame(nowMs: nowMs) {
                if pkt.priority == .p0Critical {
                    return (pkt, lastNonCriticalPumpMs)
                }
                if pkt.priority == .p2PreemptibleMap && assessment.shouldPauseMapBitmapCache {
                    _pausedMapFrameDrops += 1
                    coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
                    if !withinCooldown, let deferred = deferredNonCritical {
                        deferredNonCritical = nil
                        return commitNonCritical(deferred)
                    }
                    return nil
                }
                if withinCooldown {
                    if deferredNonCritical?.priority == .p1LatestTelemetry && pkt.priority == .p2PreemptibleMap {
                        coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
                        return nil
                    }
                    if let replaced = deferredNonCritical {
                        coreSession.ackTxFrame(seq: replaced.seq, nowMs: nowMs)
                    }
                    deferredNonCritical = pkt
                    return nil
                }
                if let deferred = deferredNonCritical,
                   deferred.priority == .p1LatestTelemetry,
                   pkt.priority == .p2PreemptibleMap {
                    // Preserve higher-priority P1 over newly polled P2 when cooldown expires.
                    deferredNonCritical = pkt
                    return commitNonCritical(deferred)
                }
                if let superseded = deferredNonCritical {
                    coreSession.ackTxFrame(seq: superseded.seq, nowMs: nowMs)
                    deferredNonCritical = nil
                }
                return commitNonCritical(pkt)
            }

            if !withinCooldown, let deferred = deferredNonCritical {
                deferredNonCritical = nil
                return commitNonCritical(deferred)
            }
            return nil
        }()

        guard let (pkt, prevNonCriticalMs) = selection else { return nil }
        let isP0 = (pkt.priority == .p0Critical)
        do {
            let outcome = try wearBridge.sendUwpFrame(pkt.wireBytes, isCriticalP0: isP0, nowMs: nowMs)
            lock.lock()
            coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
            lock.unlock()
            return outcome
        } catch {
            lock.lock()
            coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
            if !isP0 && lastNonCriticalPumpMs == nowMs { lastNonCriticalPumpMs = prevNonCriticalMs }
            lock.unlock()
            throw error
        }
    }
}
