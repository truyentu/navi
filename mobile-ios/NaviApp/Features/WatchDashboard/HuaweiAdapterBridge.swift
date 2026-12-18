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

public final class HuaweiUwpSessionBridge {
    private let coreSession: NaviCoreSession
    private let wearBridge: WearEngineBridge
    private let healthMonitor: BgHealthMonitor
    private var lastNonCriticalPumpMs: UInt64 = 0
    private var deferredNonCritical: TxPacket?

    public init(
        coreSession: NaviCoreSession,
        wearBridge: WearEngineBridge,
        healthMonitor: BgHealthMonitor
    ) {
        self.coreSession = coreSession
        self.wearBridge = wearBridge
        self.healthMonitor = healthMonitor
        self.wearBridge.onDecodedWatchBytes = { [weak self] raw in
            guard let self else { return }
            _ = try? self.coreSession.handleWatchBytes(rawFrame: raw)
        }
    }

    @discardableResult
    public func pumpNextFrame(nowMs: UInt64) throws -> WearEngineSendOutcome? {
        let hz = max(0.5, healthMonitor.latestAssessment.recommendedP2pHz)
        let minIntervalMs = UInt64((1_000.0 / hz).rounded())
        let withinCooldown = lastNonCriticalPumpMs > 0
            && nowMs >= lastNonCriticalPumpMs
            && (nowMs - lastNonCriticalPumpMs) < minIntervalMs

        if let pkt = coreSession.pollNextTxFrame(nowMs: nowMs) {
            if pkt.priority == .p0Critical {
                let outcome = try wearBridge.sendUwpFrame(pkt.wireBytes, isCriticalP0: true, nowMs: nowMs)
                coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
                return outcome
            }
            if withinCooldown {
                deferredNonCritical = pkt
                return nil
            }
            deferredNonCritical = nil
            let outcome = try wearBridge.sendUwpFrame(pkt.wireBytes, isCriticalP0: false, nowMs: nowMs)
            coreSession.ackTxFrame(seq: pkt.seq, nowMs: nowMs)
            lastNonCriticalPumpMs = nowMs
            return outcome
        }

        if !withinCooldown, let deferred = deferredNonCritical {
            deferredNonCritical = nil
            let outcome = try wearBridge.sendUwpFrame(deferred.wireBytes, isCriticalP0: false, nowMs: nowMs)
            coreSession.ackTxFrame(seq: deferred.seq, nowMs: nowMs)
            lastNonCriticalPumpMs = nowMs
            return outcome
        }
        return nil
    }
}
