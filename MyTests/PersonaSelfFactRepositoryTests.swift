import Foundation
import Testing
@testable import My

@MainActor
struct PersonaSelfFactRepositoryTests {
    private static func makeRepo() -> PersonaSelfFactRepository {
        let store = PersonaSelfFactStore(container: ChatStore.makeInMemoryContainer())
        return PersonaSelfFactRepository(store: store)
    }

    @Test func addPersistsAndReturnsInserted() {
        let repo = Self.makeRepo()
        let result = repo.add(text: "My mom's name is Inês.", kind: .identity, importance: 0.9)
        guard case .inserted(let fact) = result else {
            Issue.record("Expected .inserted, got \(result)")
            return
        }
        #expect(fact.text == "My mom's name is Inês.")
        #expect(fact.kind == .identity)
        #expect(repo.facts.count == 1)
        #expect(repo.facts[0].id == fact.id)
    }

    @Test func dedupRejectsSubstringDuplicates() {
        let repo = Self.makeRepo()
        _ = repo.add(text: "Got lost in Berlin", kind: .anecdote, importance: 0.7)
        let result = repo.add(
            text: "That time I got lost in Berlin trying to find a bookstore",
            kind: .anecdote,
            importance: 0.8
        )
        #expect(result == .dropped(reason: .duplicate))
        #expect(repo.facts.count == 1)
    }

    @Test func dedupRejectsSharedBigramNearRestate() {
        let repo = Self.makeRepo()
        _ = repo.add(text: "I love jazz music", kind: .preference, importance: 0.6)
        // Different verbs, different framing, same distinctive bigram
        // ("jazz music"). Should be flagged as a duplicate.
        let result = repo.add(text: "I listen to jazz music every morning", kind: .preference, importance: 0.7)
        #expect(result == .dropped(reason: .duplicate))
        #expect(repo.facts.count == 1)
    }

    @Test func emptyTextDropped() {
        let repo = Self.makeRepo()
        let result = repo.add(text: "   ", kind: .preference, importance: 0.5)
        #expect(result == .dropped(reason: .emptyText))
        #expect(repo.facts.isEmpty)
    }

    @Test func textTrimmedAndCappedToMaxLength() {
        let repo = Self.makeRepo()
        let huge = String(repeating: "a", count: PersonaSelfFactRepository.maxTextLength + 200)
        let result = repo.add(text: "  \(huge)  ", kind: .anecdote, importance: 0.5)
        guard case .inserted(let fact) = result else {
            Issue.record("Expected .inserted, got \(result)")
            return
        }
        #expect(fact.text.count == PersonaSelfFactRepository.maxTextLength)
    }

    @Test func enabledTextsScopedByPersona() {
        let repo = Self.makeRepo()
        _ = repo.add(text: "Fact A", kind: .anecdote, importance: 0.5, personaId: "main")
        _ = repo.add(text: "Fact B", kind: .anecdote, importance: 0.5, personaId: "other")
        let texts = repo.enabledTexts(for: "main")
        #expect(texts == ["Fact A"])
    }

    @Test func identityAndOtherKindsHaveSeparateBuckets() {
        let repo = Self.makeRepo()
        // Fill identity bucket below cap. Each row's text collapses to a
        // unique two-token bigram so neither substring nor shared-bigram
        // dedup collapses them together.
        for i in 0..<3 {
            _ = repo.add(text: "slot-\(String(format: "%03d", i))", kind: .identity, importance: 0.9)
        }
        // Anecdote should not affect identity-bucket population.
        _ = repo.add(text: "Random anecdote about Lisbon", kind: .anecdote, importance: 0.3)
        let identityCount = repo.facts.filter { $0.kind == .identity }.count
        let anecdoteCount = repo.facts.filter { $0.kind == .anecdote }.count
        #expect(identityCount == 3)
        #expect(anecdoteCount == 1)
    }

    @Test func evictionWithinSharedOtherKindsBucket() {
        let repo = Self.makeRepo()
        // Saturate the "other kinds" bucket with low-importance rows. Each
        // row collapses to a unique two-token bigram ("slot NNN"), avoiding
        // both substring containment and the shared-bigram dedup.
        let cap = PersonaSelfFactRepository.otherKindsCap
        for i in 0..<cap {
            _ = repo.add(text: "slot-\(String(format: "%03d", i))", kind: .anecdote, importance: 0.1)
        }
        #expect(repo.facts.filter { $0.kind == .anecdote }.count == cap)

        // A higher-importance preference should evict the weakest anecdote
        // (anecdote and preference share the bucket).
        let result = repo.add(text: "High value preference", kind: .preference, importance: 0.95)
        guard case .inserted = result else {
            Issue.record("Expected eviction-driven insert, got \(result)")
            return
        }
        let total = repo.facts.filter { $0.kind != .identity }.count
        #expect(total == cap)
        #expect(repo.facts.contains { $0.kind == .preference && $0.text == "High value preference" })
    }

    @Test func evictionDropsLowImportanceCandidate() {
        let repo = Self.makeRepo()
        let cap = PersonaSelfFactRepository.otherKindsCap
        for i in 0..<cap {
            _ = repo.add(text: "fact \(String(format: "%03d", i))", kind: .anecdote, importance: 0.7)
        }
        let result = repo.add(text: "weak candidate", kind: .anecdote, importance: 0.2)
        #expect(result == .dropped(reason: .importanceTooLow))
        #expect(repo.facts.filter { $0.kind != .identity }.count == cap)
    }

    @Test func deleteRemovesFromCacheAndStore() {
        let repo = Self.makeRepo()
        guard case .inserted(let fact) = repo.add(text: "to delete", kind: .ongoing, importance: 0.5) else {
            Issue.record("setup failed")
            return
        }
        repo.delete(id: fact.id)
        #expect(repo.facts.isEmpty)
    }

    @Test func resetForDeleteWipesAll() {
        let repo = Self.makeRepo()
        _ = repo.add(text: "a", kind: .identity, importance: 0.9)
        _ = repo.add(text: "b", kind: .anecdote, importance: 0.5)
        repo.resetForDelete()
        #expect(repo.facts.isEmpty)
    }
}

@MainActor
struct PersonaSelfFactStoreTests {
    @Test func roundTripPreservesKindAndImportance() throws {
        let store = PersonaSelfFactStore(container: ChatStore.makeInMemoryContainer())
        let fact = PersonaSelfFact(
            id: "f1",
            text: "I always order black coffee.",
            importance: 0.66,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            kind: .preference,
            personaId: Persona.defaultId,
            firstMentionedInTurn: "turn-1"
        )
        try store.upsert(fact)
        let loaded = try store.loadAll()
        #expect(loaded.count == 1)
        let f = try #require(loaded.first)
        #expect(f.text == fact.text)
        #expect(f.kind == .preference)
        #expect(f.importance == fact.importance)
        #expect(f.firstMentionedInTurn == "turn-1")
    }

    @Test func deleteAllClearsRows() throws {
        let store = PersonaSelfFactStore(container: ChatStore.makeInMemoryContainer())
        try store.upsert(PersonaSelfFact.fromCandidate(text: "one", kind: .anecdote, importance: 0.5))
        try store.upsert(PersonaSelfFact.fromCandidate(text: "two", kind: .anecdote, importance: 0.5))
        try store.deleteAll()
        #expect(try store.loadAll().isEmpty)
    }
}
