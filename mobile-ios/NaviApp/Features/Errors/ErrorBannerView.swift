import SwiftUI
import UIKit

public struct ErrorBannerView: View {
    public let error: LocalizedNaviError
    public let onPrimaryAction: @MainActor () -> Void

    public init(error: LocalizedNaviError, onPrimaryAction: @escaping @MainActor () -> Void) {
        self.error = error
        self.onPrimaryAction = onPrimaryAction
    }

    private var accentColor: Color {
        switch error.severity {
        case .info: return .blue
        case .warning: return .orange
        case .error, .critical: return .red
        }
    }

    private var iconName: String {
        switch error.severity {
        case .info: return "info.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error, .critical: return "xmark.octagon.fill"
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: iconName)
                    .foregroundStyle(accentColor)
                    .accessibilityHidden(true)
                Text(error.titleVi)
                    .font(.headline)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(error.messageVi)
                .font(.subheadline)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            Text(error.actionVi)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)

            Button {
                onPrimaryAction()
            } label: {
                Text(error.ctaVi)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: OnboardingLayoutSpec.minTapTargetPt)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderedProminent)
            .tint(accentColor)
            .accessibilityIdentifier("error_banner_cta_\(error.code)")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(UIColor.secondarySystemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(accentColor.opacity(0.4), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("error_banner_\(error.code)")
    }
}
