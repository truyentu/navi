import SwiftUI
import UIKit

public struct OnboardingView: View {
    @ObservedObject private var viewModel: OnboardingViewModel
    private let onCompleted: @MainActor () -> Void

    public init(viewModel: OnboardingViewModel, onCompleted: @escaping @MainActor () -> Void) {
        self.viewModel = viewModel
        self.onCompleted = onCompleted
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                OnboardingContentView(viewModel: viewModel, onCompleted: onCompleted)
            }
            .background(Color(UIColor.systemBackground))
            .navigationTitle("Chào mừng tới Navi")
            .sheet(isPresented: $viewModel.isPolicySheetPresented) {
                OfflinePolicyDetailSheet(sections: viewModel.policySections)
            }
        }
    }
}

public struct OnboardingContentView: View {
    @ObservedObject private var viewModel: OnboardingViewModel
    private let onCompleted: @MainActor () -> Void

    public init(viewModel: OnboardingViewModel, onCompleted: @escaping @MainActor () -> Void) {
        self.viewModel = viewModel
        self.onCompleted = onCompleted
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            headerSection
            offlineSummaryCard
            consentControls
            continueButton
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dẫn đường xe máy & đồng hồ thông minh")
                .font(.title2.bold())
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            if viewModel.isOfflineMode {
                Label("Đang ở Chế độ Máy bay — điều khoản sẵn sàng ngoại tuyến", systemImage: "airplane")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.blue)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
    }

    private var offlineSummaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(OfflinePolicyDocument.headlineVi)
                .font(.headline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            ForEach(viewModel.policySections) { section in
                VStack(alignment: .leading, spacing: 4) {
                    Text(section.titleVi)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(section.bodyVi)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var consentControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                viewModel.togglePolicyAcceptance()
            } label: {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: viewModel.isPolicyAccepted ? "checkmark.square.fill" : "square")
                        .font(.title3)
                        .foregroundStyle(viewModel.isPolicyAccepted ? .blue : .secondary)
                        .frame(
                            minWidth: OnboardingLayoutSpec.minTapTargetPt,
                            minHeight: OnboardingLayoutSpec.minTapTargetPt
                        )
                    Text("Tôi đồng ý với Điều khoản sử dụng & Chính sách quyền riêng tư")
                        .font(.body)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("onboarding_accept_checkbox")
            .accessibilityValue(viewModel.isPolicyAccepted ? "Đã chọn" : "Chưa chọn")

            Button {
                viewModel.openOfflinePolicySheet()
            } label: {
                Text("Đọc đầy đủ tóm tắt điều khoản ngoại tuyến")
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("onboarding_policy_detail_button")
        }
    }

    private var continueButton: some View {
        Button {
            if viewModel.completeOnboarding() {
                onCompleted()
            }
        } label: {
            Text("Bắt đầu dẫn đường")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderedProminent)
        .disabled(!viewModel.canContinue)
        .accessibilityIdentifier("onboarding_continue_button")
    }
}

private struct OfflinePolicyDetailSheet: View {
    let sections: [OfflinePolicySection]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.titleVi)
                                .font(.headline)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(section.bodyVi)
                                .font(.body)
                                .lineLimit(nil)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Điều khoản ngoại tuyến")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Đóng")
                            .frame(
                                minWidth: OnboardingLayoutSpec.minTapTargetPt,
                                minHeight: OnboardingLayoutSpec.minTapTargetPt
                            )
                            .contentShape(Rectangle())
                    }
                }
            }
        }
    }
}
