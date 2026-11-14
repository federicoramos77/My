import Foundation
import OSLog

/// Streams the assistant's reply for a given user message. The streamer does
/// not persist anything — chat persistence is handled by `ChatStore`
/// (SwiftData) on-device.
///
/// `personaSelfFacts` are the persona's *own* invented self-facts (anecdotes,
/// stated preferences, in-progress life details). Twin of `memories` but
/// inverted: `memories` is what the persona knows about the *user*,
/// `personaSelfFacts` is what the persona has committed to about *itself*.
/// Both ride on the call as wire-only payload — never persisted server-side.
///
/// The response doc is authoritative and the streamer never deletes it:
/// `deleteReply` runs only once the turn is settled, so a turn whose reply
/// is still unread can always be re-attached instead of resubmitted.
/// `clearReply` is the awaited exception: it removes an errored doc before
/// the same turn is kicked off again, so the new listener can't read the
/// old error before the server re-claims.
protocol ChatStreamer: Sendable {
    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error>

    func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error>
    func replyState(turnId: String) async throws -> ReplyDocState
    func clearReply(turnId: String) async throws
    func deleteReply(turnId: String)
}

@Observable
@MainActor
final class ChatRepository {
    private(set) var messages: [ChatMessage] = []
    private(set) var hasLoaded: Bool = false

    private let store: ChatStore
    private let streamer: ChatStreamer
    private let memories: MemoryRepository
    private let personaSelfFacts: PersonaSelfFactRepository

    init(
        store: ChatStore,
        streamer: ChatStreamer,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository
    ) {
        self.store = store
        self.streamer = streamer
        self.memories = memories
        self.personaSelfFacts = personaSelfFacts
    }

    func bootstrap(uid: String) async {
        do {
            messages = try store.loadAll()
        } catch {
            Log.chat.error("Failed to load chat history: \(error.localizedDescription, privacy: .public)")
            messages = []
        }
        hasLoaded = true
        Log.chat.info("ChatRepository loaded \(self.messages.count, privacy: .public) messages from SwiftData.")
    }

    func append(_ message: ChatMessage) {
        messages.append(message)
        persist(message)
    }

    func upsert(_ message: ChatMessage) {
        if let idx = messages.firstIndex(where: { $0.id == message.id }) {
            messages[idx] = message
        } else {
            messages.append(message)
        }
        persist(message)
    }

    func updateText(id: String, text: String) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].text = text
        do {
            try store.updateText(id: id, text: text)
        } catch {
            Log.chat.error("updateText failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func updateStatus(id: String, status: ChatMessage.Status) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].status = status
        do {
            try store.updateStatus(id: id, status: status)
        } catch {
            Log.chat.error("updateStatus failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func setDelivery(
        ids: [String],
        status: ChatMessage.Status,
        failure: ChatMessage.Failure? = nil,
        responseId: String? = nil
    ) {
        let failure = status == .failed ? failure : nil
        for id in ids {
            guard let idx = messages.firstIndex(where: { $0.id == id }) else { continue }
            messages[idx].status = status
            messages[idx].failure = failure
            if let responseId {
                var meta = messages[idx].meta ?? ChatMessage.Meta()
                meta.responseId = responseId
                messages[idx].meta = meta
            }
        }
        do {
            try store.updateDelivery(ids: ids, status: status, failure: failure, responseId: responseId)
        } catch {
            Log.chat.error("setDelivery failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    func moveToBottom(id: String, now: Date = .init()) {
        guard let idx = messages.firstIndex(where: { $0.id == id }) else { return }
        messages[idx].createdAt = now
        messages[idx].clientCreatedAt = now
        messages.sort { $0.createdAt < $1.createdAt }
        do {
            try store.updateCreatedAt(id: id, date: now)
        } catch {
            Log.chat.error("moveToBottom failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Persist a user message locally. Privacy-first: nothing leaves the device.
    /// `uid` is retained on the API for symmetry with future server-bound flows.
    func sendUserMessage(_ message: ChatMessage, uid: String) async throws {
        persist(message)
    }

    func streamReply(for turn: ChatTurn, persona: Persona?) -> AsyncThrowingStream<StreamEvent, Error> {
        let personaId = persona?.id ?? "main"
        return streamer.streamAssistantReply(
            userMessageId: turn.id,
            personaSnapshot: persona,
            history: ChatTurn.history(for: turn, in: messages),
            memories: memories.enabledTexts(for: personaId),
            personaSelfFacts: personaSelfFacts.enabledTexts(for: personaId),
            lastMessageISO: ChatTurn.lastReplyISO(before: turn, in: messages)
        )
    }

    func attachReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error> {
        streamer.attachToReply(turnId: turnId)
    }

    func replyState(turnId: String) async throws -> ReplyDocState {
        try await streamer.replyState(turnId: turnId)
    }

    func clearReply(turnId: String) async throws {
        try await streamer.clearReply(turnId: turnId)
    }

    func deleteReply(turnId: String) {
        streamer.deleteReply(turnId: turnId)
    }

    #if DEBUG
    /// Preview/test hook — replaces the in-memory cache with `seed` and skips
    /// the store. Mirrors `PersonaRepository.setForPreview`.
    func setForPreview(_ seed: [ChatMessage]) {
        messages = seed
        hasLoaded = true
    }
    #endif

    func delete(id: String) {
        messages.removeAll { $0.id == id }
        do {
            try store.delete(id: id)
        } catch {
            Log.chat.error("delete failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Wipes local chat history. Called by Settings → Delete data.
    func deleteAllLocalMessages() {
        do {
            try store.deleteAll()
        } catch {
            Log.chat.error("deleteAll failed: \(error.localizedDescription, privacy: .public)")
        }
        messages = []
    }

    /// Persist a server-generated proactive reply (assistant bubbles arriving
    /// without a preceding user message). Each bubble lands as its own
    /// `ChatMessage` row with `meta.kind == "proactive"` so the UI and any
    /// future analytics can tell the two flows apart.
    ///
    /// Photo-moment pings deliver the response in two snapshots — text
    /// bubbles first, then the same doc updated with an inline image. The
    /// repository re-invokes this method on the second snapshot; upserts
    /// keep the bubble rows stable, and the image lands as an extra
    /// assistant message with `imageData` populated, appended after the
    /// text bubbles. The photo row's id is derived from the pingId so the
    /// second call is also idempotent.
    @discardableResult
    func receiveProactiveReply(
        pingId: String,
        bubbles: [ProactiveBubble],
        image: ProactiveImage?
    ) -> [ChatMessage] {
        guard !bubbles.isEmpty else { return [] }
        var inserted: [ChatMessage] = []
        let now = Date()
        for bubble in bubbles {
            let id = UUID(uuidString: bubble.id)?.uuidString ?? bubble.id
            let message = ChatMessage(
                id: id,
                role: .assistant,
                text: bubble.text.chatSafe,
                createdAt: now,
                clientCreatedAt: now,
                status: .sent,
                meta: .init(kind: "proactive", responseId: pingId)
            )
            upsert(message)
            inserted.append(message)
        }
        if let image {
            // Stable id from pingId so a second `.modified` snapshot (or a
            // listener reattach replaying the cached doc) doesn't append
            // a duplicate photo bubble.
            let imageId = "proactive-photo-\(pingId)"
            let photoMessage = ChatMessage(
                id: imageId,
                role: .assistant,
                text: image.caption ?? "",
                createdAt: now.addingTimeInterval(0.001),
                clientCreatedAt: now.addingTimeInterval(0.001),
                status: .sent,
                meta: .init(kind: "proactive", responseId: pingId),
                imageData: image.data,
                imageMimeType: image.mimeType
            )
            upsert(photoMessage)
            inserted.append(photoMessage)
        }
        Log.chat.info("Persisted \(inserted.count, privacy: .public) proactive items for ping=\(pingId, privacy: .public) (image=\(image != nil, privacy: .public)).")
        return inserted
    }

    /// Persist a chat-response doc the streamer never finished consuming —
    /// usually because the user force-killed the app while the cloud
    /// function was mid-flight. Mirrors `receiveProactiveReply` but the
    /// kind is `"chat-recovery"` so analytics can tell the two flows apart.
    ///
    /// Bubble and photo row keys go through
    /// `FirebaseChatStreamer.canonicalBubbleId(_:)` so they match what the
    /// live `FirebaseChatStreamer` path persists for the same server-issued
    /// ids. Without that shared canonicalisation a live bubble (raw
    /// lowercase server UUID) and the same bubble re-arriving via
    /// recovery (UUID-normalised, uppercase) landed under two different
    /// row keys and SwiftData's case-sensitive `.unique` constraint kept
    /// both — surfacing as duplicated assistant bubbles after the user
    /// backgrounded mid-photo.
    ///
    /// `imageIntentId` is the server-issued intent id from the orphan
    /// doc's `image` payload. When present, the photo row's id is the
    /// canonical form of that intent id — same key the live `.photo`
    /// event would land under, so a live photo + recovery photo collapse
    /// into one upsert. `nil` falls back to the legacy
    /// `"chat-recovery-photo-{responseId}"` derivation so docs written by
    /// older cloud-function builds still land their photo somewhere.
    @discardableResult
    func receiveChatRecovery(
        responseId: String,
        bubbles: [ProactiveBubble],
        image: ProactiveImage?,
        imageIntentId: String?,
        imageScene: String?,
        imageFraming: PhotoFraming?
    ) -> [ChatMessage] {
        guard !bubbles.isEmpty || image != nil else { return [] }
        var inserted: [ChatMessage] = []
        let now = Date()
        for (offset, bubble) in bubbles.enumerated() {
            let id = FirebaseChatStreamer.canonicalBubbleId(bubble.id)
            let message = ChatMessage(
                id: id,
                role: .assistant,
                text: bubble.text.chatSafe,
                createdAt: now.addingTimeInterval(Double(offset) * 0.001),
                clientCreatedAt: now.addingTimeInterval(Double(offset) * 0.001),
                status: .sent,
                meta: .init(kind: "chat-recovery", responseId: responseId)
            )
            upsert(message)
            inserted.append(message)
        }
        if let image {
            let imageId = imageIntentId
                .map(FirebaseChatStreamer.canonicalBubbleId)
                ?? "chat-recovery-photo-\(responseId)"
            let photoMessage = ChatMessage(
                id: imageId,
                role: .assistant,
                text: "",
                createdAt: now.addingTimeInterval(Double(bubbles.count) * 0.001),
                clientCreatedAt: now.addingTimeInterval(Double(bubbles.count) * 0.001),
                status: .sent,
                meta: .init(kind: "chat-recovery", responseId: responseId),
                imageData: image.data,
                imageMimeType: image.mimeType,
                imageScene: imageScene,
                imageFraming: imageFraming
            )
            upsert(photoMessage)
            inserted.append(photoMessage)
        }
        Log.chat.info("Recovered \(inserted.count, privacy: .public) chat items for responseId=\(responseId, privacy: .public) (image=\(image != nil, privacy: .public)).")
        return inserted
    }

    private func persist(_ message: ChatMessage) {
        do {
            try store.upsert(message)
        } catch {
            Log.chat.error("persist failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
