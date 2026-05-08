import Foundation
import OSLog

enum OnboardingStep: Hashable {
    case ageGate
    case name
    case relationship
    case personality
    case interests
    case style
    case palette
    case appearance
    case review
    case generating
    case done
}

extension OnboardingStep {
    static let totalProgressSteps: Int = 9

    var progressIndex: Int {
        switch self {
        case .ageGate: return 1
        case .name: return 2
        case .relationship: return 3
        case .personality: return 4
        case .interests: return 5
        case .style: return 6
        case .palette: return 7
        case .appearance: return 8
        case .review: return 9
        case .generating, .done: return 0  // hide progress
        }
    }
}

@Observable
@MainActor
final class OnboardingViewModel {
    enum GenerationPhase: Equatable {
        case idle
        case generating
        case complete
        case failed(String)
    }

    enum RegenerationPhase: Equatable {
        case idle
        case regenerating
        case failed(String)
    }

    let input = PersonaInput()
    var generationPhase: GenerationPhase = .idle
    var regenerationPhase: RegenerationPhase = .idle
    var generatedPersona: Persona?

    private let personaService: PersonaService
    private let personaRepository: PersonaRepository

    init(personaService: PersonaService, personaRepository: PersonaRepository) {
        self.personaService = personaService
        self.personaRepository = personaRepository
    }

    #if DEBUG
    /// Preview factory: spins up an in-memory `PersonaStore` so SwiftUI
    /// previews can construct an `OnboardingViewModel` without wiring the
    /// app's real container. Keeps the production initializer strict.
    static func preview(backend: PersonaBackend = MockPersonaBackend()) -> OnboardingViewModel {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        return OnboardingViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo
        )
    }
    #endif

    func generate(uid: String) async {
        guard generationPhase != .complete else { return }
        do {
            generationPhase = .generating
            let persona = try await personaService.onboardCreatePersona(input.snapshot, uid: uid)
            generatedPersona = persona
            // Persist + hydrate before flipping to .complete so a kill-and-
            // relaunch between here and "Say hi" resumes straight to chat
            // (via the bootstrap "returning user" path) with images already
            // local — DoneView never needs a network fallback.
            personaRepository.save(persona)
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: persona)
            generationPhase = .complete
            Log.onboarding.info("Persona generated: \(persona.displayName, privacy: .public)")
        } catch {
            generationPhase = .failed(error.localizedDescription)
            Log.onboarding.error("Generation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func retry(uid: String) async {
        generationPhase = .idle
        generatedPersona = nil
        await generate(uid: uid)
    }

    /// Regenerate just the user-visible images (headshot + full body) — the
    /// underlying reference is preserved server-side, so identity stays
    /// stable across regenerations.
    func regenerateImages(uid: String) async {
        guard regenerationPhase != .regenerating else { return }
        do {
            regenerationPhase = .regenerating
            let persona = try await personaService.regeneratePersonaImages(
                uid: uid,
                snapshot: input.snapshot
            )
            // Keep reference URL/path from the previous persona — the
            // server preserves them and the regenerate response doesn't
            // echo them back.
            let merged: Persona
            if var current = generatedPersona {
                current.headshotStoragePath = persona.headshotStoragePath
                current.headshotURL = persona.headshotURL
                current.fullBodyStoragePath = persona.fullBodyStoragePath
                current.fullBodyURL = persona.fullBodyURL
                current.updatedAt = persona.updatedAt
                merged = current
            } else {
                merged = persona
            }
            generatedPersona = merged
            personaRepository.save(merged)
            await PersonaImageHydrator(repository: personaRepository).hydrate(persona: merged, force: true)
            regenerationPhase = .idle
            Log.onboarding.info("Persona images regenerated")
        } catch {
            regenerationPhase = .failed(error.localizedDescription)
            Log.onboarding.error("Regeneration failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
