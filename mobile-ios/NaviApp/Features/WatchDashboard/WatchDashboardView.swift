import SwiftUI
import UIKit
import NaviCoreStub

public struct LiveWatchPreviewCard: View {
    public let appearance: WatchAppearanceConfig
    public let telemetry: WatchTelemetrySummary

    public init(appearance: WatchAppearanceConfig, telemetry: WatchTelemetrySummary) {
        self.appearance = appearance
        self.telemetry = telemetry
    }

    private var surfaceColor: Color {
        switch appearance.powerMode {
        case .trueBlackOled: return .black
        case .dimSleep: return Color.black.opacity(0.85)
        case .alwaysOn, .autoEco: return Color(UIColor.secondarySystemBackground)
        }
    }

    private var foregroundColor: Color {
        switch appearance.powerMode {
        case .trueBlackOled, .dimSleep: return .white
        case .alwaysOn, .autoEco: return .primary
        }
    }

    private var routeTint: Color {
        switch appearance.routeColor {
        case .blue: return .blue
        case .green: return .green
        case .yellow: return .yellow
        case .orange: return .orange
        case .purple: return .purple
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(telemetry.modelName)
                    .font(.headline)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Text("Pin \(telemetry.batteryPct)%")
                    .font(.caption.monospacedDigit())
            }

            HStack(spacing: 8) {
                Text("08:30")
                    .font(.system(size: appearance.clockFontPt, weight: .bold, design: .rounded))
                Spacer()
                Text("Xoay \(appearance.rotationDeg.rawValue)°")
                    .font(.caption)
            }

            Text("\(appearance.uiStyle.labelVi) • 189/11 Hoàng Cầm")
                .font(.system(size: appearance.streetFontPt, weight: .medium))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            RoundedRectangle(cornerRadius: 4)
                .fill(routeTint)
                .frame(height: appearance.routeStrokeWidthPt)

            if appearance.powerMode == .autoEco {
                Text("Eco • Map bật khi sắp rẽ")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
            }

            Text("Trống \(String(format: "%.1f", telemetry.freeStorageMb)) MB • \(telemetry.installedAppsCount) app • v\(telemetry.watchAppVersion)")
                .font(.caption)
                .opacity(0.8)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(foregroundColor)
        .padding(appearance.safeAreaInsetPt + 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(surfaceColor)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("live_watch_preview_card")
    }
}

public struct WatchDashboardView: View {
    @ObservedObject private var viewModel: WatchDashboardViewModel

    public init(viewModel: WatchDashboardViewModel) { self.viewModel = viewModel }

    public var body: some View {
        NavigationStack {
            ScrollView {
                WatchDashboardContentView(viewModel: viewModel)
            }
            .navigationTitle("Đồng hồ & Pin")
        }
    }
}

public struct WatchDashboardContentView: View {
    @ObservedObject private var viewModel: WatchDashboardViewModel

    public init(viewModel: WatchDashboardViewModel) { self.viewModel = viewModel }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            LiveWatchPreviewCard(appearance: viewModel.appearance, telemetry: viewModel.telemetry)
            powerModeSection
            WatchCustomizationSection(viewModel: viewModel)
            rotationSection
            hapticSection
            trustActionSection
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var powerModeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chế độ màn hình AMOLED").font(.headline)
            ForEach(WatchPowerMode.allCases, id: \.rawValue) { mode in
                Button { viewModel.setPowerMode(mode) } label: {
                    HStack {
                        Text(mode.labelVi).lineLimit(nil)
                        Spacer()
                        if viewModel.appearance.powerMode == mode { Image(systemName: "checkmark.circle.fill") }
                    }
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var rotationSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Xoay toàn cục (đồng nhất 4 kiểu)").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 8)], spacing: 8) {
                ForEach(WatchRotationDeg.allCases, id: \.rawValue) { deg in
                    Button { viewModel.setRotation(deg) } label: {
                        Text("\(deg.rawValue)°")
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.appearance.rotationDeg == deg ? .blue : .secondary)
                }
            }
        }
    }

    private var hapticSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ma trận rung (Cường độ \(viewModel.hapticMatrix.strengthLevel)/3 • Cooldown ≥ \(viewModel.hapticMatrix.cooldownS)s)")
                .font(.headline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                hapticPresetButton("Tắt rung", .off)
                hapticPresetButton("Đầy đủ", .full)
                hapticPresetButton("Tài xế", .driverFocus)
                hapticPresetButton("Chỉ Phạt nguội", .speedCamOnly)
            }
            HStack(spacing: 8) {
                Button { viewModel.updateHapticStrength(level: viewModel.hapticMatrix.strengthLevel &+ 1) } label: {
                    Text("Cường độ +").frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)
                Button { viewModel.updateHapticCooldown(seconds: viewModel.hapticMatrix.cooldownS &+ 5) } label: {
                    Text("Cooldown +5s").frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)
            }
        }
    }

    private func hapticPresetButton(_ title: String, _ preset: HapticPreset) -> some View {
        Button { viewModel.applyHapticPreset(preset) } label: {
            Text(title)
                .lineLimit(nil)
                .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .tint(viewModel.hapticMatrix.preset == preset ? .blue : .secondary)
    }

    private var trustActionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { viewModel.requestOfflineWatchUpdate() } label: {
                Text("Cập nhật ứng dụng đồng hồ (100% Ngoại tuyến)")
                    .lineLimit(nil)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }.buttonStyle(.borderedProminent)

            Button { viewModel.yieldConnectionToCompanion() } label: {
                Text("Trả kết nối cho ứng dụng hãng")
                    .lineLimit(nil)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }.buttonStyle(.bordered)

            Button(role: .destructive) { viewModel.requestWatchUninstall() } label: {
                Text("Gỡ ứng dụng khỏi đồng hồ")
                    .lineLimit(nil)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }.buttonStyle(.bordered)

            if let note = viewModel.lastStatusNoteVi {
                Text(note).font(.footnote).foregroundStyle(.secondary)
                    .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
