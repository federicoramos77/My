import SwiftUI

/// Destructive-action warning shown before the questionnaire. Creating a new
/// persona permanently replaces the current one and clears the conversation.
struct CreateWarningView: View {
    @Environment(Palette.self) private var palette
    let currentPersonaName: String
    let onContinue: () -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.18))
                        .frame(width: 120, height: 120)
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 48, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                VStack(spacing: 14) {
                    Text("Create someone new")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("This permanently replaces \(currentPersonaName) and clears your conversation with them. It can't be undone.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 24)
                    Text("Creating takes about 2 minutes once you've answered a few questions.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textTertiary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.top, 4)
                }
                .padding(.top, 32)
                Spacer()
                VStack(spacing: 12) {
                    PrimaryButton(title: "Create new") {
                        HapticFeedback.tap()
                        onContinue()
                    }
                    Button {
                        HapticFeedback.tap()
                        onCancel()
                    } label: {
                        Text("Keep \(currentPersonaName)")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
    }
}
