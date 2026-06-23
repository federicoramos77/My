import SwiftUI

struct PersonaPaletteView: View {
    /// Defaults match Flow A's progress header; the first-run flow passes its
    /// own (`step: 3, totalSteps: FirstRunStep.totalProgressSteps`). The view
    /// itself is VM-agnostic — it only touches the `Palette` environment — so
    /// both flows share this one screen.
    var step: Int = OnboardingStep.palette.progressIndex
    var totalSteps: Int = OnboardingStep.totalProgressSteps
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: step,
            totalSteps: totalSteps,
            title: "Pick a vibe.",
            subtitle: "The chat stays dark. This colors the small accents — bubbles, buttons, highlights. You can change it later."
        ) {
            VStack(spacing: 20) {
                HuePickerPreview()
                HueGrid()
            }
        } footer: {
            PrimaryButton(title: "Continue", action: onNext)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaPaletteView(onNext: {})
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
