import SwiftUI
import UIKit

public struct ClipboardBannerView: View {
    public let detectedUrl: String
    public let onNavigate: @MainActor () -> Void
    public let onDismiss: @MainActor () -> Void

    public init(
        detectedUrl: String,
        onNavigate: @escaping @MainActor () -> Void,
        onDismiss: @escaping @MainActor () -> Void
    ) {
        self.detectedUrl = detectedUrl
        self.onNavigate = onNavigate
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Phát hiện liên kết bản đồ trong bộ nhớ tạm", systemImage: "doc.on.clipboard")
                .font(.subheadline.weight(.semibold))
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            Text(detectedUrl)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)

            HStack(spacing: 10) {
                Button {
                    onNavigate()
                } label: {
                    Text("Dẫn đường ngay")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderedProminent)

                Button {
                    onDismiss()
                } label: {
                    Text("Bỏ qua")
                        .frame(
                            minWidth: OnboardingLayoutSpec.minTapTargetPt,
                            minHeight: OnboardingLayoutSpec.minTapTargetPt
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("clipboard_prompt_banner")
    }
}

public struct ShareExtensionView: View {
    @ObservedObject private var clipboardViewModel: ClipboardBannerViewModel
    @State private var manualText: String = ""
    private let onRouteResolved: @MainActor (ShareParseOutcome) -> Void

    public init(
        clipboardViewModel: ClipboardBannerViewModel,
        onRouteResolved: @escaping @MainActor (ShareParseOutcome) -> Void
    ) {
        self.clipboardViewModel = clipboardViewModel
        self.onRouteResolved = onRouteResolved
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let url = clipboardViewModel.detectedUrl {
                        ClipboardBannerView(
                            detectedUrl: url,
                            onNavigate: {
                                Task { @MainActor in
                                    await clipboardViewModel.acceptDetectedClipboardLink()
                                    if let outcome = clipboardViewModel.lastOutcome {
                                        onRouteResolved(outcome)
                                    }
                                }
                            },
                            onDismiss: { clipboardViewModel.dismissBanner() }
                        )
                    }

                    Text("Nhận liên kết chia sẻ từ Google Maps, Apple Maps, Zalo hoặc Messenger:")
                        .font(.subheadline)
                        .lineLimit(nil)
                        .fixedSize(horizontal: false, vertical: true)

                    TextField("Dán liên kết hoặc tin nhắn chứa tọa độ", text: $manualText)
                        .textFieldStyle(.roundedBorder)
                        .frame(minHeight: OnboardingLayoutSpec.minTapTargetPt)
                        .accessibilityIdentifier("share_manual_input")

                    Button {
                        Task { @MainActor in
                            await clipboardViewModel.parseManualInput(manualText)
                            if let outcome = clipboardViewModel.lastOutcome {
                                onRouteResolved(outcome)
                            }
                        }
                    } label: {
                        Text("Phân tích & mở lộ trình")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderedProminent)

                    if let error = clipboardViewModel.bannerError {
                        ErrorBannerView(error: error) {
                            manualText = ""
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Chia sẻ liên kết")
            .onAppear { clipboardViewModel.checkClipboardOnForeground() }
        }
    }
}
