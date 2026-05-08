import Foundation
import OSLog

/// App-level repository for the persona's *own* invented self-facts.
///
/// Design twin of `MemoryRepository`, with the inversion called out:
/// - `MemoryRepository` stores facts the **user** has shared about
///   themselves (visible in Settings, can be pinned/disabled).
/// - `PersonaSelfFactRepository` stores facts the **persona** has invented
///   about *itself* during chat (hidden from the user — there is no
///   Settings surface, only a `#if DEBUG` inspector).
///
/// ### Caps and eviction
///
/// Self-facts split by `SelfFactKind`. Identity facts ("my mom's name is
/// Carla") are stable identity slots and pin near 1.0 — losing one to a
/// junk anecdote would cause the persona to contradict itself, so they
/// have their own dedicated cap and never evict cross-kind. Other kinds
/// (anecdote / preference / ongoing) share a single combined cap.
///
/// Eviction policy: when adding a new fact would exceed the cap for its
/// bucket, remove the lowest-importance existing fact in the *same*
/// bucket if the new candidate beats it. Identity → identity; everything
/// else → other-kind. Ties keep the older row.
///
/// ### Dedup
///
/// Same case-insensitive substring-containment check used by
/// `MemoryRepository.isDuplicate(text:personaId:)` — catches near-restates
/// of the same anecdote without semantic matching. Semantic dedup is a
/// later-iteration problem.
@Observable
@MainActor
final class PersonaSelfFactRepository {
    /// Identity slot cap. Generous because identity facts are tiny and
    /// load-bearing — running out of identity room would silently force the
    /// persona to drop established facts about itself.
    static let identityCap = 30
    /// Combined cap across `anecdote`, `preference`, `ongoing`. Sized so the
    /// system prompt never balloons past the chat callable's token budget.
    static let otherKindsCap = 70
    /// Hard text cap to keep one rogue anecdote from dominating the prompt.
    /// Anything over this is trimmed before insert.
    static let maxTextLength = 800

    private(set) var facts: [PersonaSelfFact] = []
    private(set) var hasLoaded: Bool = false

    private let store: PersonaSelfFactStore

    init(store: PersonaSelfFactStore) {
        self.store = store
    }

    func bootstrap() async {
        do {
            facts = sortedForDisplay(try store.loadAll())
        } catch {
            Log.personaSelfFact.error("Failed to load self-facts: \(error.localizedDescription, privacy: .public)")
            facts = []
        }
        hasLoaded = true
        Log.personaSelfFact.info("PersonaSelfFactRepository loaded \(self.facts.count, privacy: .public) self-facts.")
    }

    /// Self-fact texts for the given persona. Order follows `facts`, which is
    /// kept importance-desc / updatedAt-desc by `sortedForDisplay`.
    /// Injected into both chat and proactive system prompts.
    func enabledTexts(for personaId: String) -> [String] {
        facts
            .filter { $0.personaId == personaId }
            .map(\.text)
    }

    enum AddResult: Equatable {
        case inserted(PersonaSelfFact)
        case dropped(reason: DropReason)

        enum DropReason: Equatable {
            case duplicate
            case importanceTooLow
            case emptyText
        }
    }

    /// Add an extracted candidate. Applies trim, dedup, length cap, and
    /// kind-aware bucket eviction. Returns the inserted fact (so callers can
    /// log `firstMentionedInTurn`) or a drop reason.
    @discardableResult
    func add(
        text: String,
        kind: SelfFactKind,
        importance: Double,
        personaId: String = Persona.defaultId,
        turnId: String? = nil
    ) -> AddResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .dropped(reason: .emptyText) }
        let bounded = String(trimmed.prefix(Self.maxTextLength))
        guard !isDuplicate(text: bounded, personaId: personaId) else {
            return .dropped(reason: .duplicate)
        }

        let candidate = PersonaSelfFact.fromCandidate(
            text: bounded,
            kind: kind,
            importance: importance,
            personaId: personaId,
            turnId: turnId
        )

        let cap = capFor(kind: kind)
        let bucket = factsInBucket(for: kind, personaId: personaId)
        if bucket.count < cap {
            persist(candidate)
            return .inserted(candidate)
        }

        guard let weakest = bucket.min(by: { $0.importance < $1.importance }),
              candidate.importance > weakest.importance else {
            return .dropped(reason: .importanceTooLow)
        }
        do {
            try store.replace(deletingId: weakest.id, with: candidate)
        } catch {
            Log.personaSelfFact.error("Eviction replace failed: \(error.localizedDescription, privacy: .public)")
            return .dropped(reason: .importanceTooLow)
        }
        facts.removeAll { $0.id == weakest.id }
        facts.append(candidate)
        facts = sortedForDisplay(facts)
        Log.personaSelfFact.info("Evicted self-fact id=\(weakest.id, privacy: .public) imp=\(weakest.importance, privacy: .public) for new imp=\(candidate.importance, privacy: .public).")
        return .inserted(candidate)
    }

    func delete(id: String) {
        do {
            try store.delete(id: id)
        } catch {
            Log.personaSelfFact.error("delete failed: \(error.localizedDescription, privacy: .public)")
        }
        facts.removeAll { $0.id == id }
    }

    func deleteAll() {
        do {
            try store.deleteAll()
        } catch {
            Log.personaSelfFact.error("deleteAll failed: \(error.localizedDescription, privacy: .public)")
        }
        facts = []
    }

    /// Wipe local self-fact state. Called by Settings → Delete data alongside
    /// `MemoryRepository.resetForDelete()`.
    func resetForDelete() {
        deleteAll()
    }

    #if DEBUG
    /// Preview/test hook — replaces the in-memory cache with `seed` and skips
    /// the store. Mirrors `MemoryRepository.setForPreview`.
    func setForPreview(_ seed: [PersonaSelfFact]) {
        facts = sortedForDisplay(seed)
        hasLoaded = true
    }
    #endif

    // MARK: - Helpers

    private func capFor(kind: SelfFactKind) -> Int {
        switch kind.bucket {
        case .identity: return Self.identityCap
        case .shared: return Self.otherKindsCap
        }
    }

    /// All facts in the same eviction bucket as `kind` for `personaId`.
    /// `identity` is its own bucket; everything else shares one.
    private func factsInBucket(for kind: SelfFactKind, personaId: String) -> [PersonaSelfFact] {
        let target = kind.bucket
        return facts.filter { $0.personaId == personaId && $0.kind.bucket == target }
    }

    private func persist(_ fact: PersonaSelfFact) {
        do {
            try store.upsert(fact)
            facts.append(fact)
            facts = sortedForDisplay(facts)
        } catch {
            Log.personaSelfFact.error("persist failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func sortedForDisplay(_ source: [PersonaSelfFact]) -> [PersonaSelfFact] {
        source.sorted { lhs, rhs in
            if lhs.importance != rhs.importance { return lhs.importance > rhs.importance }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    /// Same dedup heuristic as `MemoryRepository.isDuplicate(text:personaId:)`.
    /// Cheap substring-containment in either direction; catches "Got lost in
    /// Berlin" vs "That time I got lost in Berlin trying to find a bookstore"
    /// without semantic matching.
    private func isDuplicate(text: String, personaId: String) -> Bool {
        let needle = text.lowercased()
        for existing in facts where existing.personaId == personaId {
            let hay = existing.text.lowercased()
            if hay == needle { return true }
            if hay.contains(needle) || needle.contains(hay) { return true }
        }
        return false
    }
}
