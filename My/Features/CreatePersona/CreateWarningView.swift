import SwiftUI

/// Destructive-action warning shown before the questionnaire. Creating a new
/// persona permanently replaces the current one and clears the conversation.
struct CreateWarningView: View {
    @Environment(Palette.self) private var palette
    let currentPersonaName: String?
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
                    Text("Create your own persona")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .multilineTextAlignment(.center)
                    Text(currentPersonaName.map { "This permanently replaces \($0) and clears your conversation with them. It can't be undone." } ?? "Choose their personality, interests, and appearance. Prefer to start chatting right away? Choose a ready-made persona instead.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 24)
                    Text("Create one custom persona for free, during onboarding or later. Subscribe to create more. Generation usually takes about 2 minutes and may take longer. You can cancel while it runs.")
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
                        Text(currentPersonaName.map { "Keep \($0)" } ?? "Choose a ready-made persona")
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
