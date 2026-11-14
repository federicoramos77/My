import Foundation
import SwiftData

/// On-device persistence for chat messages.
///
/// Privacy-first: chat messages never leave the device. SwiftData is the
/// source of truth; ChatRepository keeps an in-memory cache for the views and
/// writes through to this store on every mutation.
@MainActor
final class ChatStore {
    let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    static nonisolated func makeContainer() -> ModelContainer {
        let schema = Schema([
            ChatMessageEntity.self,
            MemoryEntity.self,
            PersonaEntity.self,
            PersonaImageEntity.self,
            PersonaSelfFactEntity.self,
            PendingPersonaJobEntity.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create ChatStore container: \(error)")
        }
    }

    static nonisolated func makeInMemoryContainer() -> ModelContainer {
        let schema = Schema([
            ChatMessageEntity.self,
            MemoryEntity.self,
            PersonaEntity.self,
            PersonaImageEntity.self,
            PersonaSelfFactEntity.self,
            PendingPersonaJobEntity.self,
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("Failed to create in-memory ChatStore container: \(error)")
        }
    }

    private var context: ModelContext { container.mainContext }

    func loadAll() throws -> [ChatMessage] {
        let descriptor = FetchDescriptor<ChatMessageEntity>(
            sortBy: [SortDescriptor(\.createdAt, order: .forward)]
        )
        return try context.fetch(descriptor).map { $0.toMessage() }
    }

    func upsert(_ message: ChatMessage) throws {
        if let existing = try fetch(id: message.id) {
            existing.text = message.text
            existing.statusRaw = message.status.rawValue
            existing.failureRaw = message.failure?.rawValue
            existing.createdAt = message.createdAt
            existing.metaKind = message.meta?.kind
            existing.metaResponseId = message.meta?.responseId
            // Image fields land on the second upsert for two-pass flows
            // (proactive photo-moment text-then-image, chat-recovery
            // photo follow-up). Skipping them on update silently dropped
            // photos on the existing-row branch.
            existing.imageData = message.imageData
            existing.imageMimeType = message.imageMimeType
            existing.imageScene = message.imageScene
            existing.imageFramingRaw = message.imageFraming?.rawValue
        } else {
            context.insert(ChatMessageEntity(from: message))
        }
        try context.save()
    }

    func updateText(id: String, text: String) throws {
        guard let row = try fetch(id: id) else { return }
        row.text = text
        try context.save()
    }

    func updateStatus(id: String, status: ChatMessage.Status) throws {
        guard let row = try fetch(id: id) else { return }
        row.statusRaw = status.rawValue
        try context.save()
    }

    func updateDelivery(
        ids: [String],
        status: ChatMessage.Status,
        failure: ChatMessage.Failure?,
        responseId: String?
    ) throws {
        for id in ids {
            guard let row = try fetch(id: id) else { continue }
            row.statusRaw = status.rawValue
            row.failureRaw = failure?.rawValue
            if let responseId { row.metaResponseId = responseId }
        }
        try context.save()
    }

    func updateCreatedAt(id: String, date: Date) throws {
        guard let row = try fetch(id: id) else { return }
        row.createdAt = date
        row.clientCreatedAt = date
        try context.save()
    }

    func delete(id: String) throws {
        try context.delete(model: ChatMessageEntity.self, where: #Predicate { $0.id == id })
        try context.save()
    }

    func deleteAll() throws {
        try context.delete(model: ChatMessageEntity.self)
        try context.save()
    }

    private func fetch(id: String) throws -> ChatMessageEntity? {
        var descriptor = FetchDescriptor<ChatMessageEntity>(
            predicate: #Predicate { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
