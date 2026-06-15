import Foundation
import OSLog

@Observable
@MainActor
final class FirstRunViewModel {
    enum SelectionPhase: Equatable {
        case idle
        case selecting
        case complete
        case failed(String)
    }

    var ageGroup: AgeGroup?
    var selectionPhase: SelectionPhase = .idle
    private(set) var selectedPreset: PresetPersona?

    private let personaService: PersonaService
    private let personaRepository: PersonaRepository

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
        self.personaService = personaService
        self.personaRepository = personaRepository
    }

    /// Apply the chosen preset: copy it onto `persona/main` server-side, save
    /// the returned descriptor locally, and hydrate the shared images.
    /// Deliberately does NOT mark onboarding completed — the palette and notify
    /// steps still follow; `markOnboardingCompleted()` is called at the end of
    /// the notify step.
    func selectPreset(_ preset: PresetPersona, uid: String) async {
        guard selectionPhase != .selecting else { return }
        selectedPreset = preset
        selectionPhase = .selecting
        do {
            let persona = try await personaService.selectPresetPersona(
                presetId: preset.presetId, uid: uid
            )
            personaRepository.save(persona)
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona)
            selectionPhase = .complete
        } catch {
            Log.onboarding.error("Preset selection failed: \(error.localizedDescription, privacy: .public)")
            selectionPhase = .failed(error.localizedDescription)
        }
    }

    func retry(uid: String) async {
        guard let preset = selectedPreset else { return }
        selectionPhase = .idle
        await selectPreset(preset, uid: uid)
    }
}
