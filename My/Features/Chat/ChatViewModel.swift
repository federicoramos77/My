import Foundation
import OSLog

@Observable
@MainActor
final class ChatViewModel {
    private(set) var streamingState = ChatStreamingState()
    let renderer = StreamingTextRenderer()
    var composerText: String = ""

    private let chat: ChatRepository
    private let persona: PersonaRepository
    private let auth: AuthService

    private var currentTask: Task<Void, Never>?

    init(chat: ChatRepository, persona: PersonaRepository, auth: AuthService) {
        self.chat = chat
        self.persona = persona
        self.auth = auth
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
        renderer.reset()
        streamingState = .init()
    }

    private func consumeAssistantStream(userMessageId: String) async {
        renderer.reset()
        streamingState = .init()

        let stream = chat.streamAssistantReply(
            userMessageId: userMessageId,
            persona: persona.persona
        )
        do {
            for try await event in stream {
                if Task.isCancelled { return }
                streamingState = ChatReducer.reduce(streamingState, event)
                switch event {
                case .delta(let text):
                    renderer.enqueue(text)
                case .done(let id, _):
                    let final = renderer.displayText.isEmpty
                        ? finalTextFromStore(id: id)
                        : renderer.displayText
                    renderer.finalize(final)
                    HapticFeedback.tap()
                    let appended = chat.messages.contains(where: { $0.id == id })
                    if !appended {
                        chat.append(
                            ChatMessage(
                                id: id,
                                role: .assistant,
                                text: final,
                                createdAt: Date(),
                                clientCreatedAt: Date(),
                                status: .sent,
                                meta: nil
                            )
                        )
                    } else {
                        chat.updateText(id: id, text: final)
                    }
                    streamingState = .init()
                    renderer.reset()
                case .error(_, let message):
                    Log.chat.error("Stream error: \(message, privacy: .public)")
                case .status:
                    break
                }
            }
        } catch {
            streamingState.phase = .error(message: error.localizedDescription)
            Log.chat.error("Stream threw: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func finalTextFromStore(id: String) -> String {
        chat.messages.first(where: { $0.id == id })?.text ?? ""
    }
}
