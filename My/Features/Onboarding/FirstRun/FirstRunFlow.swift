import SwiftUI

struct FirstRunFlow: View {
    @Environment(FeatureFlags.self) private var featureFlags
    @Environment(PersonaRepository.self) private var personaRepository
    @Environment(PresetPersonaRepository.self) private var presets
    @State private var vm: FirstRunViewModel
    @State private var path: [FirstRunStep]
    @State private var createFlow: CreatePersonaFlow.Mode?
    let personaService: PersonaService
    let pendingJobStore: PendingPersonaJobStore

    init(personaService: PersonaService, personaRepository: PersonaRepository,
         pendingJobStore: PendingPersonaJobStore, recoveringCreate: Bool = false) {
        self.personaService = personaService
        self.pendingJobStore = pendingJobStore
        _path = State(initialValue: recoveringCreate ? [.picker] : [])
        _createFlow = State(initialValue: recoveringCreate ? .onboardingRecovery : nil)
        _vm = State(initialValue: FirstRunViewModel(
            personaService: personaService,
            personaRepository: personaRepository
        ))
    }

    var body: some View {
        NavigationStack(path: $path) {
            FirstRunAgeGateView { path.append(.picker) }
                .navigationDestination(for: FirstRunStep.self) { step in
                    destination(for: step)
                }
        }
        .fullScreenCover(item: $createFlow) { mode in
            CreatePersonaFlow(
                mode: mode,
                personaService: personaService,
                personaRepository: personaRepository,
                pendingJobStore: pendingJobStore,
                onDismiss: { createFlow = nil },
                onComplete: {
                    createFlow = nil
                    path.append(.palette)
                }
            )
        }
        .environment(vm)
        // Kick the roster fetch + image prefetch off at the age gate so the
        // picker's photos are already cached by the time it appears.
        .task { await presets.load() }
    }

    @ViewBuilder
    private func destination(for step: FirstRunStep) -> some View {
        switch step {
        case .picker:
            PersonaPickerView(
                onPick: { preset in path.append(.preview(preset)) },
                onCreate: {
                    if featureFlags.onboardingCustomPersonaEnabled { createFlow = .onboarding }
                }
            )
        case .preview(let preset):
            PersonaPreviewView(preset: preset) { path.append(.palette) }
        case .palette:
            PersonaPaletteView(step: 3, totalSteps: FirstRunStep.totalProgressSteps) {
                path.append(.notify)
            }
        case .notify:
            NotifyView(
                personaName: personaRepository.persona?.displayName ?? "them"
            ) { personaRepository.markOnboardingCompleted() }
        }
    }
}
