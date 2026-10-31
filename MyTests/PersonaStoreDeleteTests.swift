import Foundation
import SwiftData
import Testing
@testable import My

/// Reproduces the regression where `Settings → Delete data` removes the
/// persona from the in-memory `PersonaRepository` but the underlying
/// SwiftData row survives, so a cold-launch `bootstrap` rehydrates the
/// supposedly-deleted persona and `AppRouter` returns to chat instead of
/// onboarding.
@MainActor
struct PersonaStoreDeleteTests {
    private static func makeStore() -> (PersonaStore, ModelContainer) {
        let container = ChatStore.makeInMemoryContainer()
        return (PersonaStore(container: container), container)
    }

    private static func samplePersona(name: String = "Alex") -> Persona {
        Persona(
            id: "main",
            displayName: name,
            relationship: .friend,
            age: 28,
            gender: .woman,
            personalityTraits: ["warm"],
            interests: ["coffee"],
            textingStyle: .casual,
            textingFrequency: .medium,
            appearancePrompt: "warm smile, brown hair",
            backstory: nil,
            referenceStoragePath: nil,
            referenceURL: nil,
            headshotStoragePath: "personas/uid/headshot.jpg",
            headshotURL: URL(string: "https://example.com/headshot.jpg"),
            fullBodyStoragePath: "personas/uid/fullbody.jpg",
            fullBodyURL: URL(string: "https://example.com/fullbody.jpg"),
            createdAt: .now,
            updatedAt: .now,
            regenerateCount: 0
        )
    }

    @Test func deleteAllRemovesPersonaWithoutImages() throws {
        let (store, _) = Self.makeStore()
        try store.upsert(Self.samplePersona())
        #expect(try store.load() != nil)

        try store.deleteAll()

        #expect(try store.load() == nil, "Persona row must be gone after deleteAll")
    }

    @Test func deleteAllRemovesPersonaWithImagesViaCascadeRelationship() throws {
        let (store, _) = Self.makeStore()
        let persona = Self.samplePersona()
        try store.upsert(persona)
        try store.setImage(personaId: persona.id, kind: .headshot, data: Data([0xFF, 0xD8]))
        try store.setImage(personaId: persona.id, kind: .fullbody, data: Data([0xFF, 0xD8]))
        #expect(try store.load() != nil)
        #expect(try store.imageData(personaId: persona.id, kind: .headshot) != nil)

        try store.deleteAll()

        #expect(try store.load() == nil, "Persona row must be gone after deleteAll (with images)")
        #expect(try store.imageData(personaId: persona.id, kind: .headshot) == nil)
        #expect(try store.imageData(personaId: persona.id, kind: .fullbody) == nil)
    }

    /// Mirrors the cold-launch path: after `Settings → Delete data`, a fresh
    /// `PersonaStore` constructed from the same container (i.e. the same
    /// on-disk store) must observe an empty result on `load()`.
    @Test func deleteAllSurvivesFreshStoreOnSameContainer() throws {
        let (store, container) = Self.makeStore()
        let persona = Self.samplePersona()
        try store.upsert(persona)
        try store.setImage(personaId: persona.id, kind: .headshot, data: Data([0xFF]))

        try store.deleteAll()

        let freshStore = PersonaStore(container: container)
        #expect(try freshStore.load() == nil, "A fresh PersonaStore on the same container must not see the deleted persona")
    }

    @Test func resetForDeleteWipesRepositoryAndStore() async throws {
        let (store, container) = Self.makeStore()
        let repo = PersonaRepository(store: store, downloadImage: { _ in throw URLError(.notConnectedToInternet) })
        try store.upsert(Self.samplePersona())
        try store.setImage(personaId: "main", kind: .headshot, data: Data([0xFF]))
        await repo.bootstrap(uid: "uid")
        #expect(repo.persona != nil)
        #expect(repo.onboardingCompleted)

        repo.resetForDelete()

        #expect(repo.persona == nil)
        #expect(!repo.onboardingCompleted)

        let freshStore = PersonaStore(container: container)
        let freshRepo = PersonaRepository(store: freshStore)
        await freshRepo.bootstrap(uid: "uid")
        #expect(freshRepo.persona == nil, "After resetForDelete, a cold-launch bootstrap must not rehydrate the persona")
        #expect(!freshRepo.onboardingCompleted)
    }
}
