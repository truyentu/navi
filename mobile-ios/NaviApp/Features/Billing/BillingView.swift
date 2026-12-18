import SwiftUI
import UIKit

public struct BillingView: View {
    @ObservedObject private var viewModel: BillingViewModel

    public init(viewModel: BillingViewModel) { self.viewModel = viewModel }

    public var body: some View {
        NavigationStack {
            ScrollView {
                BillingContentView(viewModel: viewModel)
            }
            .navigationTitle("Tài khoản & Gói dịch vụ")
            .task { await viewModel.loadAppleProducts() }
            .sheet(isPresented: $viewModel.isScreenTimeGuidePresented) {
                ScreenTimeGuideSheet()
            }
        }
    }
}

public struct BillingContentView: View {
    @ObservedObject private var viewModel: BillingViewModel

    public init(viewModel: BillingViewModel) { self.viewModel = viewModel }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            entitlementCard

            if let error = viewModel.bannerError {
                ErrorBannerView(error: error) {
                    Task { @MainActor in await viewModel.handleBannerPrimaryAction() }
                }
            }

            if viewModel.entitlement.tier == .free {
                Button {
                    Task { @MainActor in await viewModel.startNonIapTrial() }
                } label: {
                    Text("Dùng thử 7 ngày miễn phí (Không cần thẻ)")
                        .font(.headline)
                        .lineLimit(nil)
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy)
                .accessibilityIdentifier("billing_start_trial_button")
            }

            appleIapSection
            accountSyncSection

            if let note = viewModel.statusNoteVi {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var entitlementCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(viewModel.entitlement.tier.labelVi)
                .font(.title3.bold())
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
            if let until = viewModel.entitlement.activeUntil {
                Text("Hiệu lực đến: \(until)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Text("Mọi tính năng dẫn đường ngoại tuyến & cập nhật đồng hồ luôn sẵn sàng.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var appleIapSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Nâng cấp qua App Store").font(.headline)
            ForEach(viewModel.products) { product in
                Button {
                    Task { @MainActor in await viewModel.purchaseAppleProduct(id: product.id) }
                } label: {
                    HStack {
                        Text(product.displayNameVi).lineLimit(nil)
                        Spacer()
                        Text(product.displayPrice).fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isBusy)
            }
        }
    }

    private var accountSyncSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { @MainActor in await viewModel.syncAccountEntitlements() }
            } label: {
                Text("Đồng bộ quyền lợi tài khoản")
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isBusy)

            Button {
                Task { @MainActor in await viewModel.restoreApplePurchases() }
            } label: {
                Text("Khôi phục giao dịch App Store")
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.bordered)
            .disabled(viewModel.isBusy)
        }
    }
}

private struct ScreenTimeGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(NaviErrorCatalog.shared.resolve(.billingIapRestricted).actionVi)
                        .font(.body)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Lưu ý: Bạn vẫn có thể kích hoạt Dùng thử 7 ngày miễn phí ngay mà không cần mở khóa mua hàng.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .navigationTitle("Hướng dẫn bật mua App Store")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Text("Đóng")
                            .frame(minWidth: OnboardingLayoutSpec.minTapTargetPt, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    }
                }
            }
        }
    }
}
