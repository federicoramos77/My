import Foundation
import OSLog

@Observable
@MainActor
final class ChatViewModel {
    private(set) var streamingState = ChatStreamingState()
    var composerText: String = ""

    /// Pills for the most recent turn that produced saved memories. Attached
    /// to the last assistant bubble's id so `ChatView` can render "✦ Memory
    /// saved" below it. Transient — not persisted, cleared on the next turn
    /// or on app relaunch by design.
    private(set) var lastTurnPills: TurnPills?

    struct TurnPills: Equatable {
        let messageId: String
        let texts: [String]
    }

    private let chat: ChatRepository
    private let persona: PersonaRepository
    private let auth: AuthService
    private let memories: MemoryRepository

    private var currentTask: Task<Void, Never>?

    init(chat: ChatRepository, persona: PersonaRepository, auth: AuthService, memories: MemoryRepository) {
        self.chat = chat
        self.persona = persona
        self.auth = auth
        self.memories = memories
    }

    var messages: [ChatMessage] { chat.messages }
    var hasLoaded: Bool { chat.hasLoaded }

    var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !streamingState.isStreamInFlight
    }

    func bootstrap() async {
        guard let uid = auth.currentUid else { return }
        if !chat.hasLoaded {
            await chat.bootstrap(uid: uid)
        }
    }

    func send() {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !streamingState.isStreamInFlight else { return }
        guard let uid = auth.currentUid else { return }

        composerText = ""
        HapticFeedback.tap()
        let userMessage = ChatMessage.userDraft(text: trimmed)
        chat.append(userMessage)

        currentTask?.cancel()
        currentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.chat.sendUserMessage(userMessage, uid: uid)
                self.chat.updateStatus(id: userMessage.id, status: .sent)
                await self.consumeAssistantStream(userMessageId: userMessage.id)
            } catch {
                self.chat.updateStatus(id: userMessage.id, status: .failed)
                self.streamingState.phase = .error(message: error.localizedDescription)
                Log.chat.error("Send failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func cancelStream() {
        currentTask?.cancel()
        currentTask = nil
        streamingState = .init()
    }

    /// Collect every bubble the server emits, then play them back locally
    /// with a typing indicator + per-bubble delay so the chat feels human.
    /// We deliberately don't render bubbles as they arrive — the server can
    /// produce a 4-bubble reply in under a second, and a real person doesn't.
    private func consumeAssistantStream(userMessageId: String) async {
        streamingState = .init()

        struct PendingBubble {
            let id: String
            let text: String
        }
        var pending: [PendingBubble] = []
        var savedMemoryTexts: [String] = []
        var responseId: String?

        let stream = chat.streamAssistantReply(
            userMessageId: userMessageId,
            persona: persona.persona
        )

        do {
            for try await event in stream {
                if Task.isCancelled { return }
                switch event {
                case .status(.thinking):
                    streamingState.phase = .thinking
                case .bubble(let id, let text):
                    pending.append(PendingBubble(id: id, text: text))
                case .memoryCandidate(let text, let importance):
                    let result = memories.addAutoCandidate(
                        text: text,
                        importance: importance,
                        personaId: persona.persona?.id ?? Persona.defaultId
                    )
                    if case .inserted(let memory) = result {
                        savedMemoryTexts.append(memory.text)
                    }
                case .done(let rid):
                    responseId = rid
                case .error(_, let message):
                    streamingState.phase = .error(message: message)
                    Log.chat.error("Stream error: \(message, privacy: .public)")
                    return
                }
            }
        } catch {
            streamingState.phase = .error(message: error.localizedDescription)
            Log.chat.error("Stream threw: \(error.localizedDescription, privacy: .public)")
            return
        }

        guard !pending.isEmpty else {
            streamingState = .init()
            return
        }

        streamingState.responseId = responseId
        streamingState.phase = .thinking

        var lastBubbleId: String?
        for bubble in pending {
            if Task.isCancelled { return }
            let delay = typingDelay(forCharacters: bubble.text.count)
            try? await Task.sleep(for: .seconds(delay))
            if Task.isCancelled { return }

            chat.append(
                ChatMessage(
                    id: bubble.id,
                    role: .assistant,
                    text: bubble.text,
                    createdAt: Date(),
                    clientCreatedAt: Date(),
                    status: .sent,
                    meta: responseId.map { ChatMessage.Meta(kind: nil, responseId: $0) }
                )
            )
            lastBubbleId = bubble.id
            HapticFeedback.tap()
        }

        if !savedMemoryTexts.isEmpty, let id = lastBubbleId {
            lastTurnPills = TurnPills(messageId: id, texts: savedMemoryTexts)
        }

        streamingState = .init()
    }

    /// Approximates how long a real person would take to type `count`
    /// characters: a brief "noticing the message" pause plus per-character
    /// time, with jitter so successive bubbles don't feel mechanical. Capped
    /// to keep long replies from feeling like the persona has stalled out.
    private func typingDelay(forCharacters count: Int) -> Double {
        let base = 0.45
        let perChar = 0.035
        let raw = base + Double(count) * perChar
        let jittered = raw * Double.random(in: 0.85...1.2)
        return min(max(jittered, 0.6), 3.5)
    }
}
