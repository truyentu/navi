import SwiftUI
import UIKit
import NaviCoreStub

public struct MapRoutingView: View {
    @ObservedObject private var viewModel: MapRoutingViewModel
    private let defaultOrigin: GeoPoint
    private let defaultDestination: GeoPoint

    public init(
        viewModel: MapRoutingViewModel,
        defaultOrigin: GeoPoint = GeoPoint(lat: 10.7769, lon: 106.7009),
        defaultDestination: GeoPoint = GeoPoint(lat: 10.8712, lon: 106.7689)
    ) {
        self.viewModel = viewModel
        self.defaultOrigin = defaultOrigin
        self.defaultDestination = defaultDestination
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    MapCanvasBridgeView(config: viewModel.mapConfig, selectedCandidate: viewModel.selectedCandidate)
                    modeControls

                    if let error = viewModel.bannerError {
                        ErrorBannerView(error: error) {
                            if error.severity == .info {
                                viewModel.dismissBannerError()
                            } else {
                                Task {
                                    await viewModel.retryLastRoute(
                                        fallbackOrigin: defaultOrigin,
                                        fallbackDestination: defaultDestination
                                    )
                                }
                            }
                        }
                    }

                    if viewModel.servedOffline {
                        Label("Đang sử dụng lộ trình ngoại tuyến", systemImage: "wifi.slash")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.orange)
                    }

                    candidateList
                    actionButtons
                }
                .padding(16)
            }
            .navigationTitle("Bản đồ & Lộ trình")
        }
    }

    private var modeControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ForEach([TravelMode.motorcycle, .car, .walk], id: \.apiModeString) { mode in
                    Button {
                        viewModel.travelMode = mode
                    } label: {
                        Text(mode.labelVi)
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.travelMode == mode ? .blue : .secondary)
                }
            }

            Toggle("Ưu tiên đường lớn (tránh hẻm ngoằn ngoèo)", isOn: $viewModel.preferMainRoads)
                .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
        }
    }

    private var candidateList: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(viewModel.candidates, id: \.index) { candidate in
                Button {
                    viewModel.selectCandidate(index: candidate.index)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Lộ trình #\(candidate.index + 1)")
                                .font(.headline)
                            Spacer()
                            Text("\(String(format: "%.1f", Double(candidate.distanceM) / 1000.0)) km • \(max(1, candidate.durationS / 60)) phút")
                                .font(.subheadline.monospacedDigit())
                        }
                        if candidate.hasLastMileWalk {
                            Text("Đi bộ đoạn cuối \(candidate.lastMileWalkM) m")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.orange)
                        }
                        ForEach(candidate.regulations, id: \.code) { notice in
                            Text("Lưu ý: \(notice.summaryVi)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt, alignment: .leading)
                    .background(Color(UIColor.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(viewModel.selectedIndex == candidate.index ? Color.blue : Color.clear, lineWidth: 2)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                Task { await viewModel.planRoute(origin: defaultOrigin, destination: defaultDestination) }
            } label: {
                Text(viewModel.isLoading ? "Đang tính tuyến..." : "Tìm đường thử nghiệm")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isLoading)

            if viewModel.activeTripId != nil {
                Button(role: .destructive) {
                    viewModel.stopActiveTrip()
                } label: {
                    Text("Kết thúc chuyến đi")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }
                .buttonStyle(.bordered)
            } else if !viewModel.candidates.isEmpty {
                Button {
                    viewModel.startSelectedTrip()
                } label: {
                    Text("Bắt đầu dẫn đường")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
