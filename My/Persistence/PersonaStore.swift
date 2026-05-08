import Foundation
import SwiftData

/// SwiftData adapter for the persona descriptor and its associated images.
/// Mirrors the shape of `ChatStore` and `MemoryStore`. All work happens on
/// the main actor.
@MainActor
final class PersonaStore {
    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext { container.mainContext }

    // MARK: - Descriptor

    func load() throws -> Persona? {
        try fetchEntity()?.toPersona()
    }

    @discardableResult
    func upsert(_ persona: Persona) throws -> PersonaEntity {
        let entity: PersonaEntity
        if let existing = try fetch(id: persona.id) {
            existing.update(from: persona)
            entity = existing
        } else {
            entity = PersonaEntity(from: persona)
            context.insert(entity)
        }
        try context.save()
        return entity
    }

    func deleteAll() throws {
        try context.delete(model: PersonaImageEntity.self)
        try context.delete(model: PersonaEntity.self)
        try context.save()
    }

    // MARK: - Images

    func setImage(personaId: String, kind: PersonaImageKind, data: Data) throws {
        let id = kind.storageId(personaId: personaId)
        let now = Date.now
        if let existing = try fetchImage(id: id) {
            existing.data = data
            existing.updatedAt = now
        } else {
            let parent = try fetch(id: personaId)
            let entity = PersonaImageEntity(
                id: id,
                personaId: personaId,
                kindRaw: kind.rawValue,
                data: data,
                updatedAt: now,
                persona: parent
            )
            context.insert(entity)
        }
        try context.save()
    }

    func imageData(personaId: String, kind: PersonaImageKind) throws -> Data? {
        try fetchImage(id: kind.storageId(personaId: personaId))?.data
    }

    // MARK: - Helpers

    private func fetchEntity() throws -> PersonaEntity? {
        var descriptor = FetchDescriptor<PersonaEntity>()
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetch(id: String) throws -> PersonaEntity? {
        var descriptor = FetchDescriptor<PersonaEntity>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func fetchImage(id: String) throws -> PersonaImageEntity? {
        var descriptor = FetchDescriptor<PersonaImageEntity>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
