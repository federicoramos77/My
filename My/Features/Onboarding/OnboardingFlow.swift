import SwiftUI

struct OnboardingFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    @State private var vm: OnboardingViewModel
    @State private var path: [OnboardingStep] = []

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
        _vm = State(initialValue: OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository
        ))
    }

    var body: some View {
        NavigationStack(path: $path) {
            WelcomeView { path.append(.ageGate) }
                .navigationDestination(for: OnboardingStep.self) { step in
                    destinationView(for: step)
                }
        }
        .environment(vm)
    }

    @ViewBuilder
    private func destinationView(for step: OnboardingStep) -> some View {
        switch step {
        case .ageGate:
            AgeGateView { path.append(.name) }
        case .name:
            PersonaNameView { path.append(.relationship) }
        case .relationship:
            PersonaRelationshipView { path.append(.personality) }
        case .personality:
            PersonaPersonalityView { path.append(.interests) }
        case .interests:
            PersonaInterestsView { path.append(.style) }
        case .style:
            PersonaStyleView { path.append(.palette) }
        case .palette:
            PersonaPaletteView { path.append(.appearance) }
        case .appearance:
            PersonaAppearanceView { path.append(.review) }
        case .review:
            PersonaReviewView {
                path.append(.generating)
            }
        case .generating:
            GeneratingView(
                onComplete: { path.append(.done) },
                onRetry: {}
            )
        case .done:
            DoneView { commitPersona() }
        }
    }

    private func commitPersona() {
        // `OnboardingViewModel.generate` already saved the persona +
        // hydrated images into SwiftData before transitioning to .complete,
        // so by the time the user taps "Say hi" the repository is fully
        // populated. Just flip the user-confirmed flag to move to chat.
        personaRepository.markOnboardingCompleted()
    }
}
