import Foundation
import OSLog
import SwiftData

/// On-device persistence for long-term persona memory.
///
/// Memories are short, declarative facts about the user (e.g. "Has a dog
/// named Maple, age 5") that the persona uses to feel like it remembers
/// the user across sessions. Like chat messages, memories never persist
/// on the server — they are sent inline with the chat request and the
/// `chat` function emits new candidates back as part of the stream.
///
/// `roleRaw`-style raw-string persistence mirrors `ChatMessageEntity` so
/// the SwiftData schema stays free of associated-value enums and remains
/// CloudKit-ready.
@Model
final class MemoryEntity {
    @Attribute(.unique) var id: String
    var text: String
    /// 0.0–1.0 — drives eviction when the cap is reached. User-added
    /// memories pin at 1.0 so auto-extracted facts never overwrite them.
    var importance: Double
    var createdAt: Date
    var updatedAt: Date
    var sourceRaw: String
    /// Scope; always "main" in v1 (single persona). Future-proof for
    /// multi-persona without a migration.
    var personaId: String
    /// User can disable a memory in Settings without deleting it. Disabled
    /// memories aren't sent to the server but still occupy a row.
    var isEnabled: Bool

    init(
        id: String,
        text: String,
        importance: Double,
        createdAt: Date,
        updatedAt: Date,
        sourceRaw: String,
        personaId: String,
        isEnabled: Bool
    ) {
        self.id = id
        self.text = text
        self.importance = importance
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.sourceRaw = sourceRaw
        self.personaId = personaId
        self.isEnabled = isEnabled
    }
}

extension MemoryEntity {
    convenience init(from memory: Memory) {
        self.init(
            id: memory.id,
            text: memory.text,
            importance: memory.importance,
            createdAt: memory.createdAt,
            updatedAt: memory.updatedAt,
            sourceRaw: memory.source.rawValue,
            personaId: memory.personaId,
            isEnabled: memory.isEnabled
        )
    }

    func toMemory() -> Memory {
        let source: MemorySource
        if let resolved = MemorySource(rawValue: sourceRaw) {
            source = resolved
        } else {
            Log.memory.error("MemoryEntity has unknown sourceRaw=\(self.sourceRaw, privacy: .public); defaulting to .auto")
            source = .auto
        }
        return Memory(
            id: id,
            text: text,
            importance: importance,
            createdAt: createdAt,
            updatedAt: updatedAt,
            source: source,
            personaId: personaId,
            isEnabled: isEnabled
        )
    }
}

// MARK: - Domain types

struct Memory: Identifiable, Hashable, Sendable {
    let id: String
    var text: String
    var importance: Double
    var createdAt: Date
    var updatedAt: Date
    var source: MemorySource
    var personaId: String
    var isEnabled: Bool
}

enum MemorySource: String, Codable, Sendable {
    /// Extracted automatically by the `chat` function after an assistant
    /// turn. Carries an importance score in `[0.0, 1.0]`.
    case auto
    /// Added or edited by the user in Settings → Memories. Always pinned
    /// at importance 1.0 so user intent overrides auto churn.
    case user
}

extension Memory {
    /// Importance assigned to memories the user creates manually. Pins them
    /// above any auto-extracted candidate.
    static let pinnedImportance: Double = 1.0

    static func userPinned(text: String, personaId: String = "main", now: Date = .init()) -> Memory {
        Memory(
            id: UUID().uuidString,
            text: text,
            importance: pinnedImportance,
            createdAt: now,
            updatedAt: now,
            source: .user,
            personaId: personaId,
            isEnabled: true
        )
    }

    static func autoExtracted(
        text: String,
        importance: Double,
        personaId: String = "main",
        now: Date = .init()
    ) -> Memory {
        Memory(
            id: UUID().uuidString,
            text: text,
            importance: max(0.0, min(1.0, importance)),
            createdAt: now,
            updatedAt: now,
            source: .auto,
            personaId: personaId,
            isEnabled: true
        )
    }
}
