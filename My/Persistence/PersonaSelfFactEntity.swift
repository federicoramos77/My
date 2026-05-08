import Foundation
import OSLog
import SwiftData

/// On-device persistence for the **persona's own** self-facts.
///
/// Twin of `MemoryEntity` (which stores facts about the user) but inverted:
/// these are facts the persona invented about *itself* during a chat — an
/// anecdote, a stated preference, an in-progress detail of its life — that
/// must persist so the persona doesn't contradict itself a week later.
///
/// **Privacy posture: hidden from the user by design.** Self-facts are not
/// surfaced in Settings or anywhere in the user-facing UI; the only
/// inspector is `PersonaSelfFactsDebugView`, gated behind `#if DEBUG`. They
/// also never leave the device persistently — they ride along inside the
/// chat request payload for each turn and are never written server-side.
///
/// Schema kept CloudKit-ready (raw strings for enums, primitives only,
/// no associated-value enums) the same way as `MemoryEntity`.
@Model
final class PersonaSelfFactEntity {
    @Attribute(.unique) var id: String
    /// Up to ~800 chars to fit multi-sentence anecdotes ("the time I got lost
    /// in Berlin trying to find that bookstore…"). The repository enforces
    /// the cap on insert; older rows that exceed it are accepted on load.
    var text: String
    /// 0.0–1.0 — drives eviction within a kind when its cap is reached.
    /// `identity` rows pin near 1.0 so they're effectively never evicted.
    var importance: Double
    var createdAt: Date
    var updatedAt: Date
    /// Raw `SelfFactKind`. String-encoded for CloudKit-compat parity with
    /// `MemoryEntity.sourceRaw`.
    var kindRaw: String
    /// Scope; always "main" in v1 (single persona). Future-proof for
    /// multi-persona without a migration.
    var personaId: String
    /// Optional traceability — the assistant turn id that first surfaced
    /// this fact. Useful only for debugging "where did this come from?".
    var firstMentionedInTurn: String?

    init(
        id: String,
        text: String,
        importance: Double,
        createdAt: Date,
        updatedAt: Date,
        kindRaw: String,
        personaId: String,
        firstMentionedInTurn: String?
    ) {
        self.id = id
        self.text = text
        self.importance = importance
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.kindRaw = kindRaw
        self.personaId = personaId
        self.firstMentionedInTurn = firstMentionedInTurn
    }
}

extension PersonaSelfFactEntity {
    convenience init(from fact: PersonaSelfFact) {
        self.init(
            id: fact.id,
            text: fact.text,
            importance: fact.importance,
            createdAt: fact.createdAt,
            updatedAt: fact.updatedAt,
            kindRaw: fact.kind.rawValue,
            personaId: fact.personaId,
            firstMentionedInTurn: fact.firstMentionedInTurn
        )
    }

    func toFact() -> PersonaSelfFact {
        let kind: SelfFactKind
        if let resolved = SelfFactKind(rawValue: kindRaw) {
            kind = resolved
        } else {
            Log.personaSelfFact.error("PersonaSelfFactEntity has unknown kindRaw=\(self.kindRaw, privacy: .public); defaulting to .anecdote")
            kind = .anecdote
        }
        return PersonaSelfFact(
            id: id,
            text: text,
            importance: importance,
            createdAt: createdAt,
            updatedAt: updatedAt,
            kind: kind,
            personaId: personaId,
            firstMentionedInTurn: firstMentionedInTurn
        )
    }
}

// MARK: - Domain types

struct PersonaSelfFact: Identifiable, Hashable, Sendable {
    let id: String
    var text: String
    var importance: Double
    var createdAt: Date
    var updatedAt: Date
    var kind: SelfFactKind
    var personaId: String
    var firstMentionedInTurn: String?
}

/// Categorises what kind of self-fact this is. Drives caps + eviction
/// behavior in `PersonaSelfFactRepository`. Mirrors the `SelfFactKind`
/// type on the cloud-functions side (`chat/types.ts`) — keep in sync.
enum SelfFactKind: String, Codable, CaseIterable, Sendable {
    /// Stable identity slot the persona has filled in — "my mom's name is
    /// Carla", "I have a younger sister Lucia". Capped separately and never
    /// auto-evicted so identity drift doesn't happen mid-conversation.
    case identity
    /// A self-contained story or memory the persona invented — "the time I
    /// got lost in Berlin trying to find that bookstore". Highest churn.
    case anecdote
    /// Stated taste — "I can't stand cilantro", "always order black coffee".
    case preference
    /// In-progress life context — "I've been trying to learn the piano",
    /// "Sofia's been a bit off lately". Time-bounded but not anecdotal.
    case ongoing

    /// Eviction bucket: identity rows are isolated; everything else competes
    /// in a shared pool. Drives both `capFor(kind:)` and `factsInBucket`.
    enum Bucket {
        case identity
        case shared
    }

    var bucket: Bucket {
        switch self {
        case .identity: return .identity
        case .anecdote, .preference, .ongoing: return .shared
        }
    }
}

extension PersonaSelfFact {
    static func fromCandidate(
        text: String,
        kind: SelfFactKind,
        importance: Double,
        personaId: String = Persona.defaultId,
        turnId: String? = nil,
        now: Date = .init()
    ) -> PersonaSelfFact {
        PersonaSelfFact(
            id: UUID().uuidString,
            text: text,
            importance: max(0.0, min(1.0, importance)),
            createdAt: now,
            updatedAt: now,
            kind: kind,
            personaId: personaId,
            firstMentionedInTurn: turnId
        )
    }
}
