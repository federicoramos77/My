import SwiftUI

struct AgeGateView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    let onNext: () -> Void

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.ageGate.progressIndex,
            title: "First, a quick check.",
            subtitle: "This is an AI companion app. To use it, you must be 18 or older."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                Toggle(isOn: $input.ageConfirmed) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("I'm 18 or older")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Text("Required to continue.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                }
                .tint(palette.accent)
                .padding(18)
                .background(Theme.Ink.card)
                .clipShape(.rect(cornerRadius: 16))
                .overlay(
                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.Ink.separator, lineWidth: 0.6)
                )
            }
        } footer: {
            PrimaryButton(title: "Continue", isEnabled: vm.input.ageConfirmed, action: onNext)
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AgeGateView(onNext: {})
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
