import Combine
import Foundation
import SwiftUI
import UIKit

@MainActor
public final class RideJournalViewModel: ObservableObject {
    @Published public var isRecordingEnabled: Bool = true
    @Published public var retentionDays: Int = 30
    @Published public private(set) var rides: [RideRecord] = []
    @Published public private(set) var parkedPin: ParkedVehiclePin?
    @Published public private(set) var lastExportedGpx: String?

    private let store: SQLiteRideJournalStore?

    public init(store: SQLiteRideJournalStore? = nil) {
        self.store = store
        reload()
    }

    public func reload() {
        guard let store else { return }
        rides = (try? store.fetchRides()) ?? []
        parkedPin = try? store.fetchParkedPin()
    }

    public func recordCompletedRide(_ ride: RideRecord) {
        guard isRecordingEnabled else { return }
        try? store?.saveRide(ride)
        reload()
    }

    public func saveParkedPin(_ pin: ParkedVehiclePin) {
        try? store?.saveParkedPin(pin)
        reload()
    }

    public func pruneOldRides(days: Int, referenceDate: Date = Date()) {
        retentionDays = days
        _ = try? store?.pruneRides(olderThanDays: days, referenceDate: referenceDate)
        reload()
    }

    public func clearAllRides() {
        try? store?.deleteAllRides()
        lastExportedGpx = nil
        reload()
    }

    public func clearParkedPin() {
        try? store?.clearParkedPin()
        reload()
    }

    public func exportGpx(for ride: RideRecord) {
        lastExportedGpx = RideGPXExporter.exportGPX(ride: ride)
    }
}

public struct RideJournalView: View {
    @ObservedObject private var viewModel: RideJournalViewModel

    public init(viewModel: RideJournalViewModel) { self.viewModel = viewModel }

    public var body: some View {
        NavigationStack {
            ScrollView {
                RideJournalContentView(viewModel: viewModel)
            }
            .navigationTitle("Nhật ký hành trình")
        }
    }
}

public struct RideJournalContentView: View {
    @ObservedObject private var viewModel: RideJournalViewModel

    public init(viewModel: RideJournalViewModel) { self.viewModel = viewModel }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Toggle("Lưu nhật ký hành trình cục bộ (SQLite)", isOn: $viewModel.isRecordingEnabled)
                .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)

            if let pin = viewModel.parkedPin {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Vị trí đậu xe gần nhất", systemImage: "parkingsign.circle.fill").font(.headline)
                    Text(pin.noteVi).font(.subheadline).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    Button { viewModel.clearParkedPin() } label: {
                        Text("Xóa ghim đậu xe")
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }.buttonStyle(.bordered)
                }
                .padding(14)
                .background(Color(UIColor.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 8) {
                Button { viewModel.pruneOldRides(days: 30) } label: {
                    Text("Giữ 30 ngày").frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)

                Button { viewModel.pruneOldRides(days: 90) } label: {
                    Text("Giữ 90 ngày").frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)

                Button(role: .destructive) { viewModel.clearAllRides() } label: {
                    Text("Xóa tất cả").frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                }.buttonStyle(.bordered)
            }

            ForEach(viewModel.rides) { ride in
                VStack(alignment: .leading, spacing: 6) {
                    Text(ride.title).font(.headline).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    Text("\(String(format: "%.1f", ride.distanceKm)) km • TB \(String(format: "%.0f", ride.avgSpeedKph)) km/h • Max \(String(format: "%.0f", ride.maxSpeedKph)) km/h")
                        .font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                    Button { viewModel.exportGpx(for: ride) } label: {
                        Text("Xuất tệp GPX")
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }.buttonStyle(.bordered)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(UIColor.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }

            if let gpx = viewModel.lastExportedGpx {
                VStack(alignment: .leading, spacing: 8) {
                    Text("GPX 1.1 sẵn sàng chia sẻ").font(.headline)
                    ShareLink(item: gpx) {
                        Label("Chia sẻ tệp GPX", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    }.buttonStyle(.borderedProminent)
                }
                .padding(12)
                .background(Color(UIColor.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
