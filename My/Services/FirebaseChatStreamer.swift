import Foundation
import OSLog
import PersonalFirebase

/// Real `ChatStreamer` — invokes the `chat` Cloud Function via Firebase's
/// native streaming callable API and forwards each chunk as a `StreamEvent`.
///
/// The function is stateless: this streamer ships the persona descriptor and
/// recent history with every call. Chat persistence stays on-device in
/// SwiftData (privacy-first).
struct FirebaseChatStreamer: ChatStreamer {
    // Server caps history at 40; trim client-side too so we don't waste bandwidth.
    private static let maxHistory = 40
    // Match the server's 300s function timeout. Default is 70s and isn't enough
    // for a model call that includes cold start + generation.
    private static let callableTimeout: TimeInterval = 300

    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String]
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let persona = personaSnapshot else {
                        throw ChatStreamerError.missingPersona
                    }

                    let request = ChatRequestDTO(
                        userMessageId: userMessageId,
                        persona: PersonaContextDTO(persona),
                        history: history.suffix(Self.maxHistory).map(ChatHistoryDTO.init),
                        memories: memories
                    )

                    var callable: Callable<ChatRequestDTO, ChatChunkDTO> =
                        Functions.functions().httpsCallable(
                            "chat",
                            requestAs: ChatRequestDTO.self,
                            responseAs: ChatChunkDTO.self
                        )
                    callable.timeoutInterval = Self.callableTimeout

                    let stream = try callable.stream(request)
                    for try await dto in stream {
                        guard let event = StreamEvent(dto: dto) else { continue }
                        continuation.yield(event)
                    }
                    continuation.finish()
                } catch {
                    Log.chat.error("chat stream failed: \(error.localizedDescription, privacy: .public)")
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
}

private enum ChatStreamerError: LocalizedError {
    case missingPersona

    var errorDescription: String? {
        switch self {
        case .missingPersona: "Persona isn't loaded yet — try again in a moment."
        }
    }
}

// MARK: - Wire DTOs

nonisolated private struct ChatRequestDTO: Encodable, Sendable {
    let userMessageId: String
    let persona: PersonaContextDTO
    let history: [ChatHistoryDTO]
    /// Enabled long-term memory texts, importance-ordered. The server uses
    /// these to flesh out the system prompt; they are not persisted server-
    /// side. Privacy-first matches the chat history pattern: transmitted in
    /// the function call, never written to Firestore.
    let memories: [String]
}

nonisolated private struct ChatHistoryDTO: Encodable, Sendable {
    let role: String
    let text: String

    init(_ message: ChatMessage) {
        self.role = message.role.rawValue
        self.text = message.text
    }
}

// Flat DTO mirroring the server's discriminated union — a single struct with
// optionals keeps the decoder trivial; `StreamEvent.init?(dto:)` does the
// case-by-case validation.
nonisolated private struct ChatChunkDTO: Decodable, Sendable {
    let type: String
    let value: String?
    let id: String?
    let text: String?
    let importance: Double?
    let responseId: String?
    let code: String?
    let message: String?
}

private extension StreamEvent {
    init?(dto: ChatChunkDTO) {
        switch dto.type {
        case "status":
            guard let raw = dto.value, let status = Status(rawValue: raw) else { return nil }
            self = .status(status)
        case "bubble":
            guard let id = dto.id, let text = dto.text else { return nil }
            self = .bubble(id: id, text: text)
        case "memory_candidate":
            guard let text = dto.text else { return nil }
            self = .memoryCandidate(text: text, importance: dto.importance ?? 0.5)
        case "done":
            guard let rid = dto.responseId else { return nil }
            self = .done(responseId: rid)
        case "error":
            self = .error(
                code: dto.code ?? "unknown",
                message: dto.message ?? "Unknown error"
            )
        default:
            return nil
        }
    }
}
