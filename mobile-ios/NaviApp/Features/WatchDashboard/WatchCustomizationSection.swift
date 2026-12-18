import SwiftUI
import NaviCoreStub

public struct WatchCustomizationSection: View {
    @ObservedObject private var viewModel: WatchDashboardViewModel

    public init(viewModel: WatchDashboardViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Tùy chỉnh Chữ & Màu (Khóa Safe-Area)")
                .font(.headline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 8)], spacing: 8) {
                ForEach(WatchUiStyle.allCases, id: \.rawValue) { style in
                    Button {
                        viewModel.setUiStyle(style)
                    } label: {
                        Text(style.labelVi)
                            .font(.caption.weight(.semibold))
                            .lineLimit(nil)
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.appearance.uiStyle == style ? .blue : .secondary)
                }
            }

            Text("Cỡ chữ giờ (\(Int(viewModel.appearance.clockFontPt)) pt) • Tên đường (\(Int(viewModel.appearance.streetFontPt)) pt) • Nét (\(Int(viewModel.appearance.routeStrokeWidthPt)) px)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(WatchAppearanceSpec.clockPresetsPt, id: \.self) { size in
                    Button {
                        viewModel.setClockFontPt(size)
                    } label: {
                        Text("Giờ \(Int(size))")
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.appearance.clockFontPt == size ? .blue : .secondary)
                }

                Button { viewModel.adjustStreetFont(delta: -2) } label: {
                    Text("Đường -")
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)

                Button { viewModel.adjustStreetFont(delta: 2) } label: {
                    Text("Đường +")
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)

                Button { viewModel.adjustRouteStroke(delta: 1) } label: {
                    Text("Nét +")
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 8)], spacing: 8) {
                ForEach(WatchRouteColor.allCases, id: \.rawValue) { color in
                    Button {
                        viewModel.setRouteColor(color)
                    } label: {
                        Text(color.labelVi)
                            .font(.caption)
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.appearance.routeColor == color ? .blue : .secondary)
                }
            }

            Toggle("Khóa cảm ứng khi đi mưa (Rain Lock)", isOn: $viewModel.appearance.rainLockEnabled)
                .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
            Toggle("Bù khớp công-tơ-mét (+5%)", isOn: $viewModel.appearance.speedometerPlus5Pct)
                .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
        }
    }
}
