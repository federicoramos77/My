import SwiftUI

/// Shared layout shell for onboarding form steps: progress bar, heading,
/// content, and a sticky footer with the primary CTA. Keyboard-aware. Dark
/// surface throughout.
struct OnboardingScreen<Content: View, Footer: View>: View {
    let step: Int
    let totalSteps: Int
    let title: String
    let subtitle: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    init(
        step: Int,
        totalSteps: Int = OnboardingStep.totalProgressSteps,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.step = step
        self.totalSteps = totalSteps
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.footer = footer
    }

    var body: some View {
        // Sticky-footer layout. Keyboard avoidance is load-bearing here:
        // input-bearing steps (Name, Notes) put their focused field inside
        // `content()`, which sits inside the ScrollView. To keep the footer
        // above the keyboard we want the system's bottom-safe-area inset to
        // land on the *outer* VStack — not be swallowed by an
        // `.ignoresSafeArea` or a fixed `.frame(maxHeight:)` further out.
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    OnboardingHeader(
                        step: step,
                        totalSteps: totalSteps,
                        title: title,
                        subtitle: subtitle
                    )
                    content()
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 24)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)

            footer()
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .background(Theme.Ink.surface)
        }
        .background(Theme.Ink.surface)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        OnboardingScreen(
            step: 2,
            title: "What's their name?",
            subtitle: "It's how their texts will appear. You can change it later."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                RoundedRectangle(cornerRadius: 16)
                    .fill(Theme.Ink.card)
                    .frame(height: 64)
                    .overlay(alignment: .leading) {
                        Text("Name")
                            .font(Theme.Typography.serif(size: 32, weight: .medium))
                            .foregroundStyle(Theme.Ink.placeholder)
                            .padding(.leading, 18)
                    }
                RoundedRectangle(cornerRadius: 14)
                    .fill(Theme.Ink.card)
                    .frame(height: 48)
                HStack(spacing: 8) {
                    ForEach(0..<3, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 12)
                            .fill(Theme.Ink.card)
                            .frame(height: 42)
                    }
                }
            }
        } footer: {
            PrimaryButton(title: "Continue", isEnabled: true) {}
        }
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
