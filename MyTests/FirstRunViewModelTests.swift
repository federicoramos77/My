import Foundation
import Testing
@testable import My

@MainActor
struct FirstRunViewModelTests {
    private func make(
        backend: PersonaBackend
    ) -> (FirstRunViewModel, PersonaRepository) {
        let container = ChatStore.makeInMemoryContainer()
        let repo = PersonaRepository(store: PersonaStore(container: container))
        let vm = FirstRunViewModel(
            personaService: PersonaService(backend: backend),
            personaRepository: repo
        )
        return (vm, repo)
    }

    private func preset() -> PresetPersona {
        PresetPersona(
            presetId: "mei-lin", order: 1, gridTagline: "x",
            displayName: "Mei Lin", relationship: .friend, age: 27, gender: .woman,
            personalityTraits: ["witty"], interests: ["coffee"],
            headshotURL: nil, fullBodyURL: nil
        )
    }

    @Test func selectSavesPersonaAndCompletesWithoutCommittingOnboarding() async {
        let (vm, repo) = make(backend: MockPersonaBackend())
        await vm.selectPreset(preset(), uid: "u1")
        #expect(vm.selectionPhase == .complete)
        // MockPersonaBackend.selectPresetPersona returns Persona.preview with
        // displayName == presetId.capitalized; "mei-lin".capitalized == "Mei-Lin".
        // The point of the assertion is that the backend's returned persona was
        // saved — so we assert the exact value the mock produces.
        #expect(repo.persona?.displayName == "Mei-Lin")
        // Selection must NOT complete onboarding — palette/notify still follow.
        #expect(repo.onboardingCompleted == false)
    }

    @Test func selectFailureLeavesNoPersona() async {
        let (vm, repo) = make(backend: ThrowingPresetBackend())
        await vm.selectPreset(preset(), uid: "u1")
        guard case .failed = vm.selectionPhase else {
            Issue.record("Expected .failed, got \(vm.selectionPhase)")
            return
        }
        #expect(repo.persona == nil)
        #expect(repo.onboardingCompleted == false)
    }
}

struct ThrowingPresetBackend: PersonaBackend {
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String, requestID: String) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
    func cancelPersonaCreation(uid: String, requestID: String) async throws -> Bool { false }
    func deleteUserData(uid: String) async throws {}
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        throw URLError(.badServerResponse)
    }
}
