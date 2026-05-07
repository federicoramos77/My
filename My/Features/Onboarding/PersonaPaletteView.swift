import SwiftUI

struct PersonaPaletteView: View {
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: OnboardingStep.palette.progressIndex,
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
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
