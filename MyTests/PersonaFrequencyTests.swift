import Foundation
import Testing
@testable import My

@MainActor
struct PersonaFrequencyTests {
    @Test func changingFrequencySurvivesReloadAndPreservesPersona() async throws {
        let container = ChatStore.makeInMemoryContainer()
        let store = PersonaStore(container: container)
        let repo = PersonaRepository(store: store)
        let original = Persona.preview
        repo.save(original)
        let imageData = Data([1, 2, 3])
        try store.setImage(personaId: original.id, kind: .headshot, data: imageData)

        try repo.updateTextingFrequency(.low)
        #expect(repo.persona?.textingFrequency == .low)

        let reloaded = PersonaRepository(store: store)
        await reloaded.bootstrap(uid: "frequency-test")
        #expect(reloaded.persona?.textingFrequency == .low)
        #expect(reloaded.persona?.displayName == original.displayName)
        #expect(reloaded.persona?.textingStyle == original.textingStyle)
        #expect(reloaded.persona?.backstory == original.backstory)
        #expect(try store.imageData(personaId: original.id, kind: .headshot) == imageData)

        try reloaded.updateTextingFrequency(.high)
        #expect(try store.load()?.textingFrequency == .high)
        let bundle = ProactiveContextBundler().buildBundle(
            persona: try #require(reloaded.persona), history: [],
            memoryTexts: [], personaSelfFactTexts: []
        )
        #expect(bundle.persona.textingFrequency == "high")
    }

    @Test func noPersonaDoesNotCreateOne() throws {
        let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
        let repo = PersonaRepository(store: store)
        try repo.updateTextingFrequency(.high)
        #expect(repo.persona == nil)
        #expect(try store.load() == nil)
    }
}
