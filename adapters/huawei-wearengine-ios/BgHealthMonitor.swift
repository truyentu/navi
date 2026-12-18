import Foundation
#if canImport(UIKit)
import UIKit
#endif
#if canImport(os.proc)
import os.proc
#endif

public enum IphoneRamTier: String, Equatable, Sendable {
    case constrained4GB, moderate6GB, abundant8GBPlus

    public static func classify(physicalMemoryBytes: UInt64) -> IphoneRamTier {
        if physicalMemoryBytes <= 4_500_000_000 { return .constrained4GB }
        if physicalMemoryBytes <= 6_500_000_000 { return .moderate6GB }
        return .abundant8GBPlus
    }
}

public enum BgRefreshStatus: String, Equatable, Sendable {
    case available, denied, restricted

    #if canImport(UIKit)
    public init(uiStatus: UIBackgroundRefreshStatus) {
        switch uiStatus {
        case .available: self = .available
        case .denied: self = .denied
        case .restricted: self = .restricted
        @unknown default: self = .restricted
        }
    }
    #endif
}

public enum BgHealthSeverity: Int, Comparable, Equatable, Sendable {
    case healthy = 0, advisory = 1, warning = 2, critical = 3
    public static func < (lhs: BgHealthSeverity, rhs: BgHealthSeverity) -> Bool { lhs.rawValue < rhs.rawValue }
}

public struct BgHealthAssessment: Equatable, Sendable {
    public let severity: BgHealthSeverity
    public let ramTier: IphoneRamTier
    public let recommendedP2pHz: Double
    public let shouldPauseMapBitmapCache: Bool
    public let advisoryTitleVi: String?
    public let advisoryActionVi: String?
    public let suggestedCatalogCode: WearEngineCatalogCode?

    public init(
        severity: BgHealthSeverity, ramTier: IphoneRamTier, recommendedP2pHz: Double,
        shouldPauseMapBitmapCache: Bool, advisoryTitleVi: String?, advisoryActionVi: String?,
        suggestedCatalogCode: WearEngineCatalogCode?
    ) {
        self.severity = severity; self.ramTier = ramTier; self.recommendedP2pHz = recommendedP2pHz
        self.shouldPauseMapBitmapCache = shouldPauseMapBitmapCache
        self.advisoryTitleVi = advisoryTitleVi; self.advisoryActionVi = advisoryActionVi
        self.suggestedCatalogCode = suggestedCatalogCode
    }
}

public final class BgHealthMonitor {
    public static let warningWindowMs: UInt64 = 60_000
    public static let maxStoredWarnings: Int = 64
    public static let peerHeartbeatStallMs: UInt64 = 15_000

    public let physicalMemoryBytes: UInt64
    public let ramTier: IphoneRamTier
    public private(set) var latestAssessment: BgHealthAssessment
    public var onAssessmentChanged: ((BgHealthAssessment) -> Void)?

    private let notificationCenter: NotificationCenter
    private var warningTimestampsMs: [UInt64] = []
    private var lastPeerHeartbeatMs: UInt64 = 0
    private var observerTokens: [NSObjectProtocol] = []

    public var recentMemoryWarningCount: Int { warningTimestampsMs.count }

    public init(
        physicalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory,
        notificationCenter: NotificationCenter = .default,
        autoSubscribeSystemNotifications: Bool = false
    ) {
        self.physicalMemoryBytes = physicalMemoryBytes
        self.ramTier = IphoneRamTier.classify(physicalMemoryBytes: physicalMemoryBytes)
        self.notificationCenter = notificationCenter
        self.latestAssessment = Self.baselineAssessment(for: self.ramTier)
        if autoSubscribeSystemNotifications { startObservingSystemNotifications() }
    }

    deinit { stopObservingSystemNotifications() }

    public static func liveAvailableHeadroomBytes() -> UInt64? {
        #if canImport(os.proc)
        let bytes = os_proc_available_memory()
        return bytes > 0 ? UInt64(bytes) : nil
        #else
        return nil
        #endif
    }

    public func startObservingSystemNotifications() {
        stopObservingSystemNotifications()
        #if canImport(UIKit)
        let memToken = notificationCenter.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.recordMemoryWarning(nowMs: UInt64(Date().timeIntervalSince1970 * 1_000))
        }
        observerTokens.append(memToken)
        #endif
    }

    public func stopObservingSystemNotifications() {
        observerTokens.forEach { notificationCenter.removeObserver($0) }
        observerTokens.removeAll()
    }

    public func recordMemoryWarning(nowMs: UInt64) {
        pruneOldWarnings(nowMs: nowMs)
        warningTimestampsMs.append(nowMs)
        if warningTimestampsMs.count > Self.maxStoredWarnings {
            warningTimestampsMs.removeFirst(warningTimestampsMs.count - Self.maxStoredWarnings)
        }
    }

    public func recordPeerHeartbeat(nowMs: UInt64) {
        lastPeerHeartbeatMs = max(lastPeerHeartbeatMs, nowMs)
    }

    @discardableResult
    public func evaluate(
        availableHeadroomBytes: UInt64? = nil,
        isInBackground: Bool,
        isLowPowerMode: Bool,
        thermalState: ProcessInfo.ThermalState,
        backgroundRefreshStatus: BgRefreshStatus,
        nowMs: UInt64
    ) -> BgHealthAssessment {
        pruneOldWarnings(nowMs: nowMs)
        let headroom = availableHeadroomBytes ?? Self.liveAvailableHeadroomBytes()
        let recentWarnings = warningTimestampsMs.count
        let peerStalled = isInBackground && lastPeerHeartbeatMs > 0
            && nowMs >= lastPeerHeartbeatMs && (nowMs - lastPeerHeartbeatMs) > Self.peerHeartbeatStallMs

        var severity: BgHealthSeverity
        var p2pHz: Double
        var pauseBitmap = false
        var titleVi: String?
        var actionVi: String?
        var catalogCode: WearEngineCatalogCode?

        let hotOrPower = isLowPowerMode || thermalState == .serious || thermalState == .critical
        let mb: UInt64 = 1024 * 1024
        let availHeadroom = headroom ?? UInt64.max
        switch ramTier {
        case .constrained4GB:
            if recentWarnings > 0 || availHeadroom < 120 * mb || (isInBackground && hotOrPower) {
                severity = .critical; p2pHz = 0.5; pauseBitmap = true
                titleVi = "Áp lực bộ nhớ cao trên iPhone RAM 4 GB"
                actionVi = "Đóng bớt ứng dụng nặng, tắt Chế độ nguồn điện thấp và giữ Huawei Health chạy nền để tránh đứt kết nối đồng hồ."
            } else if isInBackground || availHeadroom < 220 * mb || hotOrPower || backgroundRefreshStatus != .available {
                severity = .warning; p2pHz = 1.0; pauseBitmap = isInBackground
                titleVi = "Cần giữ Huawei Health ổn định chạy nền (RAM 4 GB)"
                actionVi = "Bật Làm mới ứng dụng trong nền cho Huawei Health và tránh mở ứng dụng nặng khi dẫn đường."
            } else {
                severity = .advisory; p2pHz = 1.0
                titleVi = "Tối ưu kết nối đồng hồ cho iPhone RAM 4–6 GB"
                actionVi = "Giữ nhịp truyền 1 Hz và mở Huawei Health ở nền trước khi khởi hành."
            }
        case .moderate6GB:
            if recentWarnings >= 2 || availHeadroom < 100 * mb || (recentWarnings > 0 && isInBackground) {
                severity = .critical; p2pHz = 0.5; pauseBitmap = true
                titleVi = "Bộ nhớ nền đang bị thu hẹp trên iPhone RAM 6 GB"
                actionVi = "Đóng ứng dụng nặng và mở lại Huawei Health để duy trì đường truyền đồng hồ."
            } else if recentWarnings > 0 || availHeadroom < 180 * mb || (isInBackground && hotOrPower) || backgroundRefreshStatus != .available {
                severity = .warning; p2pHz = 1.0; pauseBitmap = recentWarnings > 0
                titleVi = "Khuyến nghị bảo vệ phiên chạy nền Huawei Health"
                actionVi = "Kiểm tra quyền Làm mới ứng dụng trong nền và tắt Chế độ nguồn điện thấp khi chạy đường dài."
            } else {
                severity = .advisory; p2pHz = 1.0
                titleVi = "Chế độ tiết kiệm bộ nhớ nền cho iPhone RAM 4–6 GB"
                actionVi = "Ứng dụng tự giữ nhịp 1 Hz để hạn chế iOS đóng Huawei Health ở chế độ nền."
            }
        case .abundant8GBPlus:
            if recentWarnings >= 2 || availHeadroom < 90 * mb {
                severity = .critical; p2pHz = 1.0; pauseBitmap = true
                titleVi = "Bộ nhớ khả dụng xuống thấp đột ngột"
                actionVi = "Đóng bớt ứng dụng nền để giữ kết nối Huawei Health ổn định."
            } else if recentWarnings > 0 || backgroundRefreshStatus != .available || thermalState == .critical {
                severity = .warning; p2pHz = 1.5
                titleVi = "Cảnh báo điều kiện chạy nền"
                actionVi = "Giữ quyền Làm mới ứng dụng trong nền được bật."
            } else {
                severity = .healthy; p2pHz = 2.0
            }
        }

        if backgroundRefreshStatus != .available {
            catalogCode = .oemAssociatedLaunchDenied
            severity = max(severity, .warning)
        } else if peerStalled && severity >= .warning {
            catalogCode = .huaweiWeError
        }

        let result = BgHealthAssessment(
            severity: severity, ramTier: ramTier, recommendedP2pHz: p2pHz,
            shouldPauseMapBitmapCache: pauseBitmap, advisoryTitleVi: titleVi,
            advisoryActionVi: actionVi, suggestedCatalogCode: catalogCode
        )
        if result != latestAssessment {
            latestAssessment = result
            onAssessmentChanged?(result)
        }
        return result
    }

    private func pruneOldWarnings(nowMs: UInt64) {
        warningTimestampsMs.removeAll { ts in nowMs >= ts && (nowMs - ts) > Self.warningWindowMs }
    }

    private static func baselineAssessment(for tier: IphoneRamTier) -> BgHealthAssessment {
        switch tier {
        case .constrained4GB, .moderate6GB:
            return BgHealthAssessment(
                severity: .advisory, ramTier: tier, recommendedP2pHz: 1.0,
                shouldPauseMapBitmapCache: false,
                advisoryTitleVi: "Tối ưu kết nối đồng hồ cho iPhone RAM 4–6 GB",
                advisoryActionVi: "Giữ Huawei Health chạy nền và bật Làm mới ứng dụng trong nền.",
                suggestedCatalogCode: nil
            )
        case .abundant8GBPlus:
            return BgHealthAssessment(
                severity: .healthy, ramTier: tier, recommendedP2pHz: 2.0,
                shouldPauseMapBitmapCache: false, advisoryTitleVi: nil,
                advisoryActionVi: nil, suggestedCatalogCode: nil
            )
        }
    }
}
