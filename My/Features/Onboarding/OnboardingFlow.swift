import SwiftUI

struct OnboardingFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    @State private var vm: OnboardingViewModel
    @State private var path: [OnboardingStep]

    /// Returning to onboarding after an app kill mid-create. The vm is
    /// pre-seeded with the captured input snapshot and the path is pushed
    /// to `.generating`, where `GeneratingView` calls
    /// `attachExistingCreateJob` instead of kicking off a fresh callable.
    let recoveringPendingCreate: Bool

    init(
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        seedInput: PersonaInput.Snapshot? = nil
    ) {
        let viewModel = OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository,
            pendingJobStore: pendingJobStore
        )
        if let seedInput {
            viewModel.seed(input: seedInput)
        }
        _vm = State(initialValue: viewModel)
        _path = State(initialValue: seedInput == nil ? [] : [.generating])
        self.recoveringPendingCreate = (seedInput != nil)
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
            PersonaInterestsView { path.append(.notes) }
        case .notes:
            PersonaNotesView { path.append(.style) }
        case .style:
            PersonaStyleView { path.append(.palette) }
        case .palette:
            PersonaPaletteView { path.append(.appearance) }
        case .appearance:
            PersonaAppearanceView { path.append(.review) }
        case .review:
            PersonaReviewView { path.append(.generating) }
        case .generating:
            GeneratingView(
                attachExistingJob: recoveringPendingCreate,
                onComplete: { path.append(.done) },
                onRetry: {}
            )
        case .done:
            DoneView { path.append(.notify) }
        case .notify:
            NotifyView(
                personaName: vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
            ) { commitPersona() }
        }
    }

    private func commitPersona() {
        personaRepository.markOnboardingCompleted()
    }
}
