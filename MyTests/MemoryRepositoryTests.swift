import Foundation
import Testing
@testable import My

@MainActor
struct MemoryRepositoryTests {
    private static func makeRepo() -> MemoryRepository {
        let store = MemoryStore(container: ChatStore.makeInMemoryContainer())
        return MemoryRepository(store: store)
    }

    @Test func dedupRejectsSubstringDuplicates() {
        let repo = Self.makeRepo()
        _ = repo.addAutoCandidate(text: "Has a dog named Maple", importance: 0.7)
        let result = repo.addAutoCandidate(
            text: "Has a dog named Maple, age 5",
            importance: 0.8
        )
        if case .dropped(.duplicate) = result {} else {
            Issue.record("Expected .dropped(.duplicate), got \(result)")
        }
        #expect(repo.memories.count == 1)
    }

    /// Reproduces the duplicate seen in Settings → Memories where two
    /// extracted facts about the same band slipped past substring-only dedup.
    @Test func dedupRejectsMenITrustNearRestate() {
        let repo = Self.makeRepo()
        _ = repo.addAutoCandidate(text: "The user likes or appreciates Men I Trust.", importance: 0.6)
        let result = repo.addAutoCandidate(
            text: "The user knows or is interested in Men I Trust.",
            importance: 0.5
        )
        if case .dropped(.duplicate) = result {} else {
            Issue.record("Expected .dropped(.duplicate), got \(result)")
        }
        #expect(repo.memories.count == 1)
    }

    @Test func userPinnedAddDeduplicates() {
        let repo = Self.makeRepo()
        _ = repo.addUserMemory(text: "Lives in Buenos Aires")
        let result = repo.addUserMemory(text: "Currently lives in Buenos Aires with two cats")
        if case .dropped(.duplicate) = result {} else {
            Issue.record("Expected .dropped(.duplicate), got \(result)")
        }
        #expect(repo.memories.count == 1)
    }

    @Test func unrelatedFactsBothPersist() {
        let repo = Self.makeRepo()
        _ = repo.addAutoCandidate(text: "Has a sister named Lucia", importance: 0.7)
        let result = repo.addAutoCandidate(text: "Works as a graphic designer", importance: 0.7)
        if case .inserted = result {} else {
            Issue.record("Expected .inserted, got \(result)")
        }
        #expect(repo.memories.count == 2)
    }
}
