import Foundation
import OSLog

/// Tunable timing for chat playback. Tweak constants to change how the
/// persona "feels".
enum ChatPlayback {
    /// During this pause, `streamingState` stays idle so a follow-up send can
    /// cancel the pending reply and restart the timer — the user can chain
    /// messages without the persona jumping in mid-thought.
    static let preReplyDelay: ClosedRange<Double> = 1.6...2.6

    static let typingBaseSeconds: Double = 1.6
    static let typingPerCharacterSeconds: Double = 0.13
    static let typingJitterRange: ClosedRange<Double> = 0.9...1.25
    static let typingMinSeconds: Double = 2.0
    static let typingMaxSeconds: Double = 9.0

    /// Lets the "sending photo" indicator register even when the image
    /// returns instantly from cache.
    static let photoSettleSeconds: Double = 0.6
}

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
        dispatch(userMessage: .userDraft(text: trimmed), uid: uid, errorLabel: "Send")
    }

    func sendPhoto(jpegData: Data, mimeType: String) {
        guard !streamingState.isStreamInFlight else { return }
        guard let uid = auth.currentUid else { return }

        HapticFeedback.tap()
        let draft = ChatMessage.userPhotoDraft(jpegData: jpegData, mimeType: mimeType)
        dispatch(userMessage: draft, uid: uid, errorLabel: "Send photo")
    }

    private func dispatch(userMessage: ChatMessage, uid: String, errorLabel: String) {
        chat.append(userMessage)
        currentTask?.cancel()
        currentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.chat.sendUserMessage(userMessage, uid: uid)
                self.chat.updateStatus(id: userMessage.id, status: .sent)

                let pause = Double.random(in: ChatPlayback.preReplyDelay)
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { return }

                await self.consumeAssistantStream(userMessageId: userMessage.id)
            } catch {
                self.chat.updateStatus(id: userMessage.id, status: .failed)
                self.streamingState.phase = .error(message: error.localizedDescription)
                Log.chat.error("\(errorLabel, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func cancelStream() {
        currentTask?.cancel()
        currentTask = nil
        streamingState = .init()
    }

    /// Bubbles arrive from the server back-to-back; we pace them locally with
    /// a per-bubble typing delay so the chat feels human. Photo intents flip
    /// to `.sendingPhoto` so the user doesn't stare at dead air while
    /// Replicate generates.
    private func consumeAssistantStream(userMessageId: String) async {
        streamingState = ChatStreamingState(phase: .thinking)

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
                    try? await Task.sleep(for: .seconds(ChatPlayback.photoSettleSeconds))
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

    private func typingDelay(forCharacters count: Int) -> Double {
        let raw = ChatPlayback.typingBaseSeconds
            + Double(count) * ChatPlayback.typingPerCharacterSeconds
        let jittered = raw * Double.random(in: ChatPlayback.typingJitterRange)
        return min(max(jittered, ChatPlayback.typingMinSeconds), ChatPlayback.typingMaxSeconds)
    }
}
