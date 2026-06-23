import SwiftUI

struct FirstRunFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
    @Environment(PresetPersonaRepository.self) private var presets
    @State private var vm: FirstRunViewModel
    @State private var path: [FirstRunStep] = []

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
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
        .environment(vm)
        // Kick the roster fetch + image prefetch off at the age gate so the
        // picker's photos are already cached by the time it appears.
        .task { await presets.load() }
    }

    @ViewBuilder
    private func destination(for step: FirstRunStep) -> some View {
        switch step {
        case .picker:
            PersonaPickerView { preset in path.append(.preview(preset)) }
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
