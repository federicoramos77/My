import SwiftUI

/// Shared layout shell for onboarding form steps: progress bar, heading,
/// content, and a sticky footer with the primary CTA. Keyboard-aware. Dark
/// surface throughout.
struct OnboardingScreen<Content: View, Footer: View>: View {
    let step: Int
    let title: String
    let subtitle: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer

    init(
        step: Int,
        title: String,
        subtitle: String? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.step = step
        self.title = title
        self.subtitle = subtitle
        self.content = content
        self.footer = footer
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                OnboardingHeader(
                    step: step,
                    totalSteps: OnboardingStep.totalProgressSteps,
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer()
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .background(Theme.Ink.surface)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Ink.surface)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
