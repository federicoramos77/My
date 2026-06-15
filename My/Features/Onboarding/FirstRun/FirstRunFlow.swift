import SwiftUI

struct FirstRunFlow: View {
    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var personaRepository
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
    }

    @ViewBuilder
    private func destination(for step: FirstRunStep) -> some View {
        switch step {
        case .ageGate:
            FirstRunAgeGateView { path.append(.picker) }
        case .picker:
            PersonaPickerView { preset in path.append(.preview(preset)) }
        case .preview(let preset):
            PersonaPreviewView(preset: preset) { path.append(.palette) }
        case .palette:
            FirstRunPaletteView { path.append(.notify) }
        case .notify:
            NotifyView(
                personaName: personaRepository.persona?.displayName ?? "them"
            ) { personaRepository.markOnboardingCompleted() }
        }
    }
}
