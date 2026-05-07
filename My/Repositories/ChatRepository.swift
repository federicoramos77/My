import Foundation
import OSLog

/// Streams the assistant's reply for a given user message. The streamer does
/// not persist anything — chat persistence is handled by `ChatStore`
/// (SwiftData) on-device.
protocol ChatStreamer: Sendable {
    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage]
    ) -> AsyncThrowingStream<StreamEvent, Error>
}

@Observable
@MainActor
final class ChatRepository {
    private(set) var messages: [ChatMessage] = []
    private(set) var hasLoaded: Bool = false

    private let store: ChatStore
    private let streamer: ChatStreamer

    init(store: ChatStore, streamer: ChatStreamer) {
        self.store = store
        self.streamer = streamer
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

    /// Persist a user message locally. Privacy-first: nothing leaves the device.
    /// `uid` is retained on the API for symmetry with future server-bound flows.
    func sendUserMessage(_ message: ChatMessage, uid: String) async throws {
        persist(message)
    }

    func streamAssistantReply(
        userMessageId: String,
        persona: Persona?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        streamer.streamAssistantReply(
            userMessageId: userMessageId,
            personaSnapshot: persona,
            history: messages
        )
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

    private func persist(_ message: ChatMessage) {
        do {
            try store.upsert(message)
        } catch {
            Log.chat.error("persist failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
