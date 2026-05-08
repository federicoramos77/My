import Foundation
import OSLog

/// App-level repository for persona memory. Owns the in-memory cache the views
/// observe and writes through to `MemoryStore` (SwiftData) on every mutation.
/// Mirrors the shape of `ChatRepository`.
///
/// ### Cap and eviction
///
/// At most `Self.cap` *enabled* memories influence the persona at any time.
/// Adding a new auto-extracted memory beyond the cap evicts the lowest-
/// importance enabled memory only if the new one beats it. Disabled memories
/// stay around as tombstones (they don't count toward the cap).
@Observable
@MainActor
final class MemoryRepository {
    /// Maximum number of *enabled* memories that can influence the persona at
    /// once.
    static let cap = 50

    private(set) var memories: [Memory] = []
    private(set) var hasLoaded: Bool = false

    private let store: MemoryStore

    init(store: MemoryStore) {
        self.store = store
    }

    func bootstrap() async {
        do {
            memories = sortedForDisplay(try store.loadAll())
        } catch {
            Log.memory.error("Failed to load memories: \(error.localizedDescription, privacy: .public)")
            memories = []
        }
        hasLoaded = true
        Log.memory.info("MemoryRepository loaded \(self.memories.count, privacy: .public) memories.")
    }

    /// Enabled memory texts for the given persona, in importance-desc order.
    /// This is what gets sent to the chat function.
    func enabledTexts(for personaId: String) -> [String] {
        enabledMemories(for: personaId).map(\.text)
    }

    private func enabledMemories(for personaId: String) -> [Memory] {
        memories.filter { $0.isEnabled && $0.personaId == personaId }
    }

    /// Outcome of an `add` attempt. Useful for the chat-side pill (only show
    /// the pill when the candidate was actually persisted) and for the
    /// Settings UI when a manual add can't fit.
    enum AddResult {
        case inserted(Memory)
        /// Auto candidate lost the eviction contest, or duplicate of existing.
        case dropped(reason: DropReason)
        /// Manual add couldn't fit and the user must free space first.
        case capReachedManual

        enum DropReason {
            case duplicate
            case importanceTooLow
        }
    }

    /// Add an auto-extracted candidate. Applies dedup and cap eviction.
    @discardableResult
    func addAutoCandidate(text: String, importance: Double, personaId: String = Persona.defaultId) -> AddResult {
        guard let trimmed = trimmedAndUnique(text: text, personaId: personaId) else {
            return .dropped(reason: .duplicate)
        }
        let candidate = Memory.autoExtracted(text: trimmed, importance: importance, personaId: personaId)

        let enabled = enabledMemories(for: personaId)
        if enabled.count < Self.cap {
            persist(candidate)
            return .inserted(candidate)
        }
        // Ties go to the existing (older) memory.
        guard let weakest = enabled.min(by: { $0.importance < $1.importance }),
              candidate.importance > weakest.importance else {
            return .dropped(reason: .importanceTooLow)
        }
        do {
            try store.delete(id: weakest.id)
        } catch {
            Log.memory.error("Eviction delete failed: \(error.localizedDescription, privacy: .public)")
            return .dropped(reason: .importanceTooLow)
        }
        memories.removeAll { $0.id == weakest.id }
        persist(candidate)
        Log.memory.info("Evicted memory id=\(weakest.id, privacy: .public) imp=\(weakest.importance, privacy: .public) for new imp=\(candidate.importance, privacy: .public).")
        return .inserted(candidate)
    }

    /// Add a user-pinned memory from Settings. Caller must check `canAddManual`
    /// first — this method refuses if the cap is reached, since silently
    /// evicting another memory during an explicit user add would surprise the
    /// user.
    @discardableResult
    func addUserMemory(text: String, personaId: String = Persona.defaultId) -> AddResult {
        guard let trimmed = trimmedAndUnique(text: text, personaId: personaId) else {
            return .dropped(reason: .duplicate)
        }
        guard canAddManual(personaId: personaId) else { return .capReachedManual }

        let memory = Memory.userPinned(text: trimmed, personaId: personaId)
        persist(memory)
        return .inserted(memory)
    }

    /// `true` when the user can add a new manual memory without first deleting
    /// an existing one.
    func canAddManual(personaId: String = Persona.defaultId) -> Bool {
        enabledMemories(for: personaId).count < Self.cap
    }

    /// Update text on an existing memory. Importance and source aren't touched.
    func updateText(id: String, newText: String) {
        let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let idx = memories.firstIndex(where: { $0.id == id }),
              memories[idx].text != trimmed else { return }
        memories[idx].text = trimmed
        memories[idx].updatedAt = .now
        do {
            try store.upsert(memories[idx])
        } catch {
            Log.memory.error("updateText failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setEnabled(id: String, enabled: Bool) {
        guard let idx = memories.firstIndex(where: { $0.id == id }),
              memories[idx].isEnabled != enabled else { return }
        memories[idx].isEnabled = enabled
        memories[idx].updatedAt = .now
        do {
            try store.upsert(memories[idx])
        } catch {
            Log.memory.error("setEnabled failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func delete(id: String) {
        do {
            try store.delete(id: id)
        } catch {
            Log.memory.error("delete failed: \(error.localizedDescription, privacy: .public)")
        }
        memories.removeAll { $0.id == id }
    }

    func deleteAll() {
        do {
            try store.deleteAll()
        } catch {
            Log.memory.error("deleteAll failed: \(error.localizedDescription, privacy: .public)")
        }
        memories = []
    }

    /// Wipe local memory state. Used by Settings → Delete data.
    func resetForDelete() {
        deleteAll()
    }

    #if DEBUG
    /// Preview/test hook — replaces the in-memory cache with `seed` and skips
    /// the store. Lets previews assert behavior at specific importance/source
    /// combinations without staging through `bootstrap()`.
    func setForPreview(_ seed: [Memory]) {
        memories = sortedForDisplay(seed)
        hasLoaded = true
    }
    #endif

    // MARK: - Helpers

    private func persist(_ memory: Memory) {
        do {
            try store.upsert(memory)
            memories.append(memory)
            memories = sortedForDisplay(memories)
        } catch {
            Log.memory.error("persist failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Order: importance desc, then most recently updated first. The Settings
    /// list and the system-prompt projection both rely on this.
    private func sortedForDisplay(_ source: [Memory]) -> [Memory] {
        source.sorted { lhs, rhs in
            if lhs.importance != rhs.importance { return lhs.importance > rhs.importance }
            return lhs.updatedAt > rhs.updatedAt
        }
    }

    /// Returns the trimmed text if it's non-empty and not a near-duplicate of
    /// any existing memory for the persona; `nil` otherwise. Both add paths
    /// share this gate so dedup behavior stays in lockstep.
    private func trimmedAndUnique(text: String, personaId: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isDuplicate(text: trimmed, personaId: personaId) else { return nil }
        return trimmed
    }

    /// Cheap text-level dedup: case-insensitive substring containment in
    /// either direction. Catches "Has a dog" vs "Has a dog named Maple"
    /// without semantic matching. Semantic dedup is a v2 problem.
    private func isDuplicate(text: String, personaId: String) -> Bool {
        let needle = text.lowercased()
        for existing in memories where existing.personaId == personaId {
            let hay = existing.text.lowercased()
            if hay == needle { return true }
            if hay.contains(needle) || needle.contains(hay) { return true }
        }
        return false
    }
}
