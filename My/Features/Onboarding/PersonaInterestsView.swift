import SwiftUI

struct PersonaInterestsView: View {
    @Environment(OnboardingViewModel.self) private var vm
    let onNext: () -> Void

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.interests.progressIndex,
            title: "What are they into?",
            subtitle: "Pick 1 to 8. They'll come up naturally in conversation."
        ) {
            StringChips(
                items: PersonaCatalog.interests,
                selection: $input.interests
            )
            HStack {
                Spacer()
                Text("\(input.interests.count) selected")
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
        (1...8).contains(vm.input.interests.count)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaInterestsView(onNext: {})
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
