import Foundation
import SwiftData

/// On-device persistence for long-term persona memory.
///
/// Privacy-first: memories never leave the device persistently. They are sent
/// inline with the chat request DTO so the model can reference them, but the
/// server doesn't keep a copy.
///
/// Mirrors `ChatStore`'s shape: a thin SwiftData adapter on top of the shared
/// `ModelContainer`, with all reads/writes on the main actor.
@MainActor
final class MemoryStore {
    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }

    func loadAll() throws -> [Memory] {
        let descriptor = FetchDescriptor<MemoryEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try context.fetch(descriptor).map { $0.toMemory() }
    }

    func upsert(_ memory: Memory) throws {
        if let existing = try fetch(id: memory.id) {
            existing.text = memory.text
            existing.importance = memory.importance
            existing.updatedAt = memory.updatedAt
            existing.sourceRaw = memory.source.rawValue
            existing.personaId = memory.personaId
            existing.isEnabled = memory.isEnabled
        } else {
            context.insert(MemoryEntity(from: memory))
        }
        try context.save()
    }

    func delete(id: String) throws {
        guard let row = try fetch(id: id) else { return }
        context.delete(row)
        try context.save()
    }

    func deleteAll() throws {
        try context.delete(model: MemoryEntity.self)
        try context.save()
    }

    private func fetch(id: String) throws -> MemoryEntity? {
        var descriptor = FetchDescriptor<MemoryEntity>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
