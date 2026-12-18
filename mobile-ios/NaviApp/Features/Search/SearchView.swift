import SwiftUI
import UIKit

public struct SearchView: View {
    @ObservedObject private var viewModel: SearchViewModel
    private let onPlaceSelected: @MainActor (SearchPlaceItem) -> Void

    public init(viewModel: SearchViewModel, onPlaceSelected: @escaping @MainActor (SearchPlaceItem) -> Void) {
        self.viewModel = viewModel
        self.onPlaceSelected = onPlaceSelected
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    searchControls

                    if viewModel.servedFromCache {
                        Label("Kết quả từ bộ nhớ đệm cục bộ 24 giờ", systemImage: "bolt.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.green)
                    }

                    if let error = viewModel.bannerError {
                        ErrorBannerView(error: error) {
                            viewModel.triggerExpandedSearch()
                        }
                    }

                    resultList
                    expandedSearchButton
                }
                .padding(16)
            }
            .navigationTitle("Tìm kiếm địa điểm")
        }
    }

    private var searchControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(
                "Nhập địa chỉ, hẻm nhiều xuyệt (vd: 189/11 Hoàng Cầm)",
                text: $viewModel.query
            )
            .textFieldStyle(.roundedBorder)
            .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
            .accessibilityIdentifier("search_query_field")
            .onChange(of: viewModel.query) { _, newValue in
                viewModel.onQueryChanged(newValue)
            }

            Toggle("Tìm song song 63 tỉnh cũ & 34 tỉnh mới", isOn: $viewModel.includeLegacy63)
                .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
                .onChange(of: viewModel.includeLegacy63) { _, _ in
                    if !viewModel.query.isEmpty {
                        viewModel.onQueryChanged(viewModel.query)
                    }
                }
        }
    }

    private var resultList: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(viewModel.results) { item in
                Button {
                    onPlaceSelected(item)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(item.provinceDisplayVi)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(nil)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt, alignment: .leading)
                    .background(Color(UIColor.secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var expandedSearchButton: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                viewModel.triggerExpandedSearch()
            } label: {
                Label("Tìm mở rộng hoặc chia sẻ từ ứng dụng bản đồ", systemImage: "magnifyingglass.circle")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("search_expanded_button")

            if viewModel.expandedSearchPrompted {
                Text("Mẹo: Chia sẻ liên kết vị trí trực tiếp từ ứng dụng bản đồ hoặc Zalo sang Navi để dẫn đường 0 phí.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
