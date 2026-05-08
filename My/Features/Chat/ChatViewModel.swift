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

    /// Stream-paced playback. Text bubbles arrive from the server back to back,
    /// but we render them with a per-bubble typing delay so the chat feels
    /// human. When the persona sends a photo, the server emits `photo_intent`
    /// while Replicate is still generating; we flip to `.sendingPhoto` so the
    /// user sees a "📷 sending…" indicator instead of dead air, then render
    /// the image bubble once the bytes arrive.
    private func consumeAssistantStream(userMessageId: String) async {
        streamingState = .init()
        streamingState.phase = .thinking

        var savedMemoryTexts: [String] = []
        var lastBubbleId: String?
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
                    let delay = typingDelay(forCharacters: text.count)
                    try? await Task.sleep(for: .seconds(delay))
                    if Task.isCancelled { return }
                    chat.append(
                        ChatMessage(
                            id: id,
                            role: .assistant,
                            text: text,
                            createdAt: Date(),
                            clientCreatedAt: Date(),
                            status: .sent,
                            meta: nil
                        )
                    )
                    lastBubbleId = id
                    HapticFeedback.tap()

                case .photoIntent:
                    streamingState.phase = .sendingPhoto

                case .photo(let id, let base64, let mimeType, let scene):
                    guard let data = Data(base64Encoded: base64) else {
                        streamingState.phase = .thinking
                        break
                    }
                    // Tiny breath so the "sending photo" indicator registers
                    // even when the image arrives quickly from cache.
                    try? await Task.sleep(for: .seconds(0.6))
                    if Task.isCancelled { return }
                    chat.append(
                        ChatMessage(
                            id: id,
                            role: .assistant,
                            text: "",
                            createdAt: Date(),
                            clientCreatedAt: Date(),
                            status: .sent,
                            meta: nil,
                            imageData: data,
                            imageMimeType: mimeType,
                            imageScene: scene
                        )
                    )
                    lastBubbleId = id
                    streamingState.phase = .thinking
                    HapticFeedback.tap()

                case .photoFailed:
                    streamingState.phase = .thinking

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

        streamingState.responseId = responseId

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
        let base = 1.2
        let perChar = 0.1
        let raw = base + Double(count) * perChar
        let jittered = raw * Double.random(in: 0.85...1.2)
        return min(max(jittered, 1.5), 8.0)
    }
}
