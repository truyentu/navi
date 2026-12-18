import Combine
import CoreGraphics
import Foundation
import NaviCoreStub

public enum WatchUiStyle: String, CaseIterable, Equatable, Sendable {
    case visualMap
    case minimalArrow
    case hud3DLane
    case sportCockpit

    public var labelVi: String {
        switch self {
        case .visualMap: return "Bản đồ trực quan"
        case .minimalArrow: return "Mũi tên tối giản"
        case .hud3DLane: return "3D Lane HUD"
        case .sportCockpit: return "Radar / Sport"
        }
    }
}

public enum WatchPowerMode: String, CaseIterable, Equatable, Sendable {
    case alwaysOn, autoEco, dimSleep, trueBlackOled

    public var labelVi: String {
        switch self {
        case .alwaysOn: return "Luôn sáng"
        case .autoEco: return "Auto Eco"
        case .dimSleep: return "Dim Sleep"
        case .trueBlackOled: return "True-Black OLED"
        }
    }
}

public enum WatchRotationDeg: Int, CaseIterable, Equatable, Sendable {
    case deg0 = 0, deg90 = 90, deg180 = 180, deg270 = 270
}

public enum WatchRouteColor: String, CaseIterable, Equatable, Sendable {
    case blue, green, yellow, orange, purple

    public var labelVi: String {
        switch self {
        case .blue: return "Xanh dương"
        case .green: return "Xanh lá"
        case .yellow: return "Vàng"
        case .orange: return "Cam"
        case .purple: return "Tím"
        }
    }
}

public enum WatchVehicleIcon: String, CaseIterable, Equatable, Sendable {
    case arrow, motorcycle, car, sportCar
}

public enum WatchZoomLevel: String, CaseIterable, Equatable, Sendable {
    case near, medium, far
}

// Bounds strictly match contracts/design-tokens/tokens.json typography & stroke rules
public enum WatchAppearanceSpec {
    public static let defaultClockFontPt: CGFloat = 26.0
    public static let minClockFontPt: CGFloat = 24.0
    public static let maxClockFontPt: CGFloat = 36.0
    public static let clockPresetsPt: [CGFloat] = [24.0, 28.0, 34.0]
    public static let defaultStreetFontPt: CGFloat = 24.0
    public static let minStreetFontPt: CGFloat = 18.0
    public static let maxStreetFontPt: CGFloat = 30.0
    public static let minRouteStrokePt: CGFloat = 4.0
    public static let maxRouteStrokePt: CGFloat = 7.0
    public static let minSafeAreaInsetPt: CGFloat = 4.0
    public static let maxSafeAreaInsetPt: CGFloat = 28.0
}

public enum WatchHapticSpec {
    public static let minCooldownSeconds: UInt8 = 15
    public static let maxCooldownSeconds: UInt8 = 60
    public static let minStrengthLevel: UInt8 = 1
    public static let maxStrengthLevel: UInt8 = 3
}

public struct WatchAppearanceConfig: Equatable, Sendable {
    public var uiStyle: WatchUiStyle
    public var powerMode: WatchPowerMode
    public var rotationDeg: WatchRotationDeg
    public var clockFontPt: CGFloat {
        didSet {
            let clamped = Self.clamp(clockFontPt, WatchAppearanceSpec.minClockFontPt, WatchAppearanceSpec.maxClockFontPt)
            if clockFontPt != clamped { clockFontPt = clamped }
        }
    }
    public var streetFontPt: CGFloat {
        didSet {
            let clamped = Self.clamp(streetFontPt, WatchAppearanceSpec.minStreetFontPt, WatchAppearanceSpec.maxStreetFontPt)
            if streetFontPt != clamped { streetFontPt = clamped }
        }
    }
    public var routeStrokeWidthPt: CGFloat {
        didSet {
            let clamped = Self.clamp(routeStrokeWidthPt, WatchAppearanceSpec.minRouteStrokePt, WatchAppearanceSpec.maxRouteStrokePt)
            if routeStrokeWidthPt != clamped { routeStrokeWidthPt = clamped }
        }
    }
    public var routeColor: WatchRouteColor
    public var vehicleIcon: WatchVehicleIcon
    public var zoomLevel: WatchZoomLevel
    public var alertDistanceM: Int {
        didSet {
            let snapped = Self.snapAlertDistance(alertDistanceM)
            if alertDistanceM != snapped { alertDistanceM = snapped }
        }
    }
    public var safeAreaInsetPt: CGFloat {
        didSet {
            let clamped = Self.clamp(safeAreaInsetPt, WatchAppearanceSpec.minSafeAreaInsetPt, WatchAppearanceSpec.maxSafeAreaInsetPt)
            if safeAreaInsetPt != clamped { safeAreaInsetPt = clamped }
        }
    }
    public var rainLockEnabled: Bool
    public var asciiNoDiacritics: Bool
    public var speedometerPlus5Pct: Bool

    public init(
        uiStyle: WatchUiStyle = .visualMap,
        powerMode: WatchPowerMode = .autoEco,
        rotationDeg: WatchRotationDeg = .deg0,
        clockFontPt: CGFloat = WatchAppearanceSpec.defaultClockFontPt,
        streetFontPt: CGFloat = WatchAppearanceSpec.defaultStreetFontPt,
        routeStrokeWidthPt: CGFloat = 5.0,
        routeColor: WatchRouteColor = .blue,
        vehicleIcon: WatchVehicleIcon = .motorcycle,
        zoomLevel: WatchZoomLevel = .medium,
        alertDistanceM: Int = 200,
        safeAreaInsetPt: CGFloat = 10.0,
        rainLockEnabled: Bool = false,
        asciiNoDiacritics: Bool = false,
        speedometerPlus5Pct: Bool = false
    ) {
        self.uiStyle = uiStyle
        self.powerMode = powerMode
        self.rotationDeg = rotationDeg
        self.clockFontPt = Self.clamp(clockFontPt, WatchAppearanceSpec.minClockFontPt, WatchAppearanceSpec.maxClockFontPt)
        self.streetFontPt = Self.clamp(streetFontPt, WatchAppearanceSpec.minStreetFontPt, WatchAppearanceSpec.maxStreetFontPt)
        self.routeStrokeWidthPt = Self.clamp(routeStrokeWidthPt, WatchAppearanceSpec.minRouteStrokePt, WatchAppearanceSpec.maxRouteStrokePt)
        self.routeColor = routeColor
        self.vehicleIcon = vehicleIcon
        self.zoomLevel = zoomLevel
        self.alertDistanceM = Self.snapAlertDistance(alertDistanceM)
        self.safeAreaInsetPt = Self.clamp(safeAreaInsetPt, WatchAppearanceSpec.minSafeAreaInsetPt, WatchAppearanceSpec.maxSafeAreaInsetPt)
        self.rainLockEnabled = rainLockEnabled
        self.asciiNoDiacritics = asciiNoDiacritics
        self.speedometerPlus5Pct = speedometerPlus5Pct
    }

    public static func clamp(_ value: CGFloat, _ minVal: CGFloat, _ maxVal: CGFloat) -> CGFloat {
        min(maxVal, max(minVal, value))
    }

    private static func snapAlertDistance(_ value: Int) -> Int {
        if value <= 150 { return 100 }
        if value <= 250 { return 200 }
        return 300
    }
}

public struct WatchTelemetrySummary: Equatable, Sendable {
    public let modelName: String
    public let batteryPct: Int
    public let freeStorageMb: Double
    public let installedAppsCount: Int
    public let watchAppVersion: String
    public let isConnected: Bool

    public init(
        modelName: String = "Xiaomi Smart Band 9 Pro",
        batteryPct: Int = 84,
        freeStorageMb: Double = 14.2,
        installedAppsCount: Int = 4,
        watchAppVersion: String = "1.0.0",
        isConnected: Bool = true
    ) {
        self.modelName = modelName
        self.batteryPct = min(100, max(0, batteryPct))
        self.freeStorageMb = max(0, freeStorageMb)
        self.installedAppsCount = max(0, installedAppsCount)
        self.watchAppVersion = watchAppVersion
        self.isConnected = isConnected
    }
}

@MainActor
public final class WatchDashboardViewModel: ObservableObject {
    @Published public var appearance: WatchAppearanceConfig
    @Published public private(set) var hapticMatrix: HapticSettings
    @Published public var telemetry: WatchTelemetrySummary
    @Published public private(set) var lastStatusNoteVi: String?

    private let coreSession: NaviCoreSessionProtocol

    public var autoEcoPillVi: String? {
        appearance.powerMode == .autoEco ? "Eco • Map bật khi sắp rẽ" : nil
    }

    public init(
        coreSession: NaviCoreSessionProtocol,
        appearance: WatchAppearanceConfig = WatchAppearanceConfig(),
        telemetry: WatchTelemetrySummary = WatchTelemetrySummary()
    ) {
        self.coreSession = coreSession
        self.appearance = appearance
        self.telemetry = telemetry
        self.hapticMatrix = HapticSettings(
            preset: .full, masterEnabled: true, turnsEnabled: true,
            speedcamEnabled: true, overspeedEnabled: true, callsEnabled: true,
            strengthLevel: 2, cooldownS: WatchHapticSpec.minCooldownSeconds
        )
        coreSession.setHapticSettings(settings: hapticMatrix)
    }

    public func setPowerMode(_ mode: WatchPowerMode) { appearance.powerMode = mode }
    public func setUiStyle(_ style: WatchUiStyle) { appearance.uiStyle = style }
    public func setRotation(_ deg: WatchRotationDeg) { appearance.rotationDeg = deg }
    public func setRouteColor(_ color: WatchRouteColor) { appearance.routeColor = color }
    public func setClockFontPt(_ size: CGFloat) { appearance.clockFontPt = size }
    public func adjustStreetFont(delta: CGFloat) { appearance.streetFontPt += delta }
    public func adjustRouteStroke(delta: CGFloat) { appearance.routeStrokeWidthPt += delta }

    public func applyHapticPreset(_ preset: HapticPreset) {
        switch preset {
        case .off:
            hapticMatrix = HapticSettings(preset: .off, masterEnabled: false, turnsEnabled: false, speedcamEnabled: false, overspeedEnabled: false, callsEnabled: false, strengthLevel: hapticMatrix.strengthLevel, cooldownS: hapticMatrix.cooldownS)
        case .full:
            hapticMatrix = HapticSettings(preset: .full, masterEnabled: true, turnsEnabled: true, speedcamEnabled: true, overspeedEnabled: true, callsEnabled: true, strengthLevel: hapticMatrix.strengthLevel, cooldownS: hapticMatrix.cooldownS)
        case .driverFocus:
            hapticMatrix = HapticSettings(preset: .driverFocus, masterEnabled: true, turnsEnabled: true, speedcamEnabled: true, overspeedEnabled: false, callsEnabled: true, strengthLevel: hapticMatrix.strengthLevel, cooldownS: hapticMatrix.cooldownS)
        case .speedCamOnly:
            hapticMatrix = HapticSettings(preset: .speedCamOnly, masterEnabled: true, turnsEnabled: false, speedcamEnabled: true, overspeedEnabled: false, callsEnabled: false, strengthLevel: hapticMatrix.strengthLevel, cooldownS: hapticMatrix.cooldownS)
        }
        coreSession.setHapticSettings(settings: hapticMatrix)
    }

    public func updateHapticFlags(turns: Bool? = nil, speedcam: Bool? = nil, overspeed: Bool? = nil, calls: Bool? = nil) {
        hapticMatrix = HapticSettings(
            preset: hapticMatrix.preset, masterEnabled: hapticMatrix.masterEnabled,
            turnsEnabled: turns ?? hapticMatrix.turnsEnabled,
            speedcamEnabled: speedcam ?? hapticMatrix.speedcamEnabled,
            overspeedEnabled: overspeed ?? hapticMatrix.overspeedEnabled,
            callsEnabled: calls ?? hapticMatrix.callsEnabled,
            strengthLevel: hapticMatrix.strengthLevel, cooldownS: hapticMatrix.cooldownS
        )
        coreSession.setHapticSettings(settings: hapticMatrix)
    }

    public func updateHapticCooldown(seconds: UInt8) {
        let clamped = min(WatchHapticSpec.maxCooldownSeconds, max(WatchHapticSpec.minCooldownSeconds, seconds))
        hapticMatrix = HapticSettings(
            preset: hapticMatrix.preset, masterEnabled: hapticMatrix.masterEnabled,
            turnsEnabled: hapticMatrix.turnsEnabled, speedcamEnabled: hapticMatrix.speedcamEnabled,
            overspeedEnabled: hapticMatrix.overspeedEnabled, callsEnabled: hapticMatrix.callsEnabled,
            strengthLevel: hapticMatrix.strengthLevel, cooldownS: clamped
        )
        coreSession.setHapticSettings(settings: hapticMatrix)
    }

    public func updateHapticStrength(level: UInt8) {
        let clamped = min(WatchHapticSpec.maxStrengthLevel, max(WatchHapticSpec.minStrengthLevel, level))
        hapticMatrix = HapticSettings(
            preset: hapticMatrix.preset, masterEnabled: hapticMatrix.masterEnabled,
            turnsEnabled: hapticMatrix.turnsEnabled, speedcamEnabled: hapticMatrix.speedcamEnabled,
            overspeedEnabled: hapticMatrix.overspeedEnabled, callsEnabled: hapticMatrix.callsEnabled,
            strengthLevel: clamped, cooldownS: hapticMatrix.cooldownS
        )
        coreSession.setHapticSettings(settings: hapticMatrix)
    }

    public func requestOfflineWatchUpdate() { lastStatusNoteVi = "Sẵn sàng cập nhật ứng dụng đồng hồ 100% ngoại tuyến." }
    public func requestWatchUninstall() { lastStatusNoteVi = "Đã gửi yêu cầu gỡ ứng dụng hiển thị khỏi đồng hồ." }
    public func yieldConnectionToCompanion() { lastStatusNoteVi = "Đã trả kết nối Bluetooth cho ứng dụng hãng đồng bộ sức khỏe." }
}
