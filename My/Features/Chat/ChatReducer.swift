import Foundation

/// Drives the streaming-draft cell shown beneath the persisted message list.
/// Pure value type, deterministic — easy to unit test.
struct ChatStreamingState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case thinking
        case typing(text: String)
        case error(message: String)
    }

    var phase: Phase = .idle
    var assistantMessageId: String?
    var responseId: String?

    var isActive: Bool {
        switch phase {
        case .idle: return false
        case .thinking, .typing, .error: return true
        }
    }

    var isStreamInFlight: Bool {
        switch phase {
        case .thinking, .typing: return true
        case .idle, .error: return false
        }
    }
}

enum ChatReducer {
    static func reduce(_ state: ChatStreamingState, _ event: StreamEvent) -> ChatStreamingState {
        var next = state
        switch event {
        case .status(.thinking):
            next.phase = .thinking
        case .status(.typing):
            if case .typing = next.phase {
                // already typing, keep buffer
            } else {
                next.phase = .typing(text: "")
            }
        case .delta(let text):
            switch next.phase {
            case .typing(let existing):
                next.phase = .typing(text: existing + text)
            default:
                next.phase = .typing(text: text)
            }
        case .done(let assistantMessageId, let responseId):
            next.assistantMessageId = assistantMessageId
            next.responseId = responseId
            next.phase = .idle
        case .error(_, let message):
            next.phase = .error(message: message)
        }
        return next
    }

    static func reset() -> ChatStreamingState { ChatStreamingState() }
}
