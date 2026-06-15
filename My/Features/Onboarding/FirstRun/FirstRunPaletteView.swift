import SwiftUI

struct FirstRunPaletteView: View {
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: 3,
            totalSteps: FirstRunStep.totalProgressSteps,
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
        FirstRunPaletteView(onNext: {})
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
