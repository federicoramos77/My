import SwiftUI

struct PersonaPersonalityView: View {
    @Environment(OnboardingViewModel.self) private var vm
    let onNext: () -> Void

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.personality.progressIndex,
            title: "How would you describe them?",
            subtitle: "Pick 2 to 6 traits."
        ) {
            StringChips(
                items: PersonaCatalog.personalityTraits,
                selection: $input.personalityTraits
            )
            HStack {
                Spacer()
                Text("\(vm.input.personalityTraits.count) selected")
                    .font(.caption)
                    .foregroundStyle(Theme.Ink.textTertiary)
                Spacer()
            }
            .padding(.top, 8)
        } footer: {
            PrimaryButton(title: "Continue", isEnabled: canProceed, action: onNext)
        }
    }

    private var canProceed: Bool {
        (2...6).contains(vm.input.personalityTraits.count)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaPersonalityView(onNext: {})
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
