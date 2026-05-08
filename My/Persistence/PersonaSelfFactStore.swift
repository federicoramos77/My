import Foundation
import SwiftData

/// On-device persistence for the persona's invented self-facts.
///
/// Direct twin of `MemoryStore` — same shape, same actor isolation. Lives
/// alongside `MemoryStore` rather than inside it because user-about-self
/// facts and persona-about-self facts have different visibility rules
/// (the former are user-editable in Settings, the latter are hidden).
@MainActor
final class PersonaSelfFactStore {
    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }

    func loadAll() throws -> [PersonaSelfFact] {
        let descriptor = FetchDescriptor<PersonaSelfFactEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try context.fetch(descriptor).map { $0.toFact() }
    }

    func upsert(_ fact: PersonaSelfFact) throws {
        if let existing = try fetch(id: fact.id) {
            existing.text = fact.text
            existing.importance = fact.importance
            existing.updatedAt = fact.updatedAt
            existing.kindRaw = fact.kind.rawValue
            existing.personaId = fact.personaId
            existing.firstMentionedInTurn = fact.firstMentionedInTurn
        } else {
            context.insert(PersonaSelfFactEntity(from: fact))
        }
        try context.save()
    }

    func delete(id: String) throws {
        guard let row = try fetch(id: id) else { return }
        context.delete(row)
        try context.save()
    }

    /// Eviction-and-insert in a single save. Used by the repository to avoid
    /// a double `context.save()` on the hot eviction path.
    func replace(deletingId evictId: String, with fact: PersonaSelfFact) throws {
        if let row = try fetch(id: evictId) {
            context.delete(row)
        }
        if let existing = try fetch(id: fact.id) {
            existing.text = fact.text
            existing.importance = fact.importance
            existing.updatedAt = fact.updatedAt
            existing.kindRaw = fact.kind.rawValue
            existing.personaId = fact.personaId
            existing.firstMentionedInTurn = fact.firstMentionedInTurn
        } else {
            context.insert(PersonaSelfFactEntity(from: fact))
        }
        try context.save()
    }

    func deleteAll() throws {
        try context.delete(model: PersonaSelfFactEntity.self)
        try context.save()
    }

    private func fetch(id: String) throws -> PersonaSelfFactEntity? {
        var descriptor = FetchDescriptor<PersonaSelfFactEntity>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
