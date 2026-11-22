import Foundation

/// Drives the typing / sending-photo cell beneath the message list. Replies
/// arrive as whole bubbles, so `.thinking` covers both waiting on the server
/// and the gap before the next bubble. Failures are persisted on the
/// messages themselves, never shown through this state.
struct ChatStreamingState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case thinking
        case sendingPhoto
    }

    var phase: Phase = .idle
    var responseId: String?

    var isStreamInFlight: Bool {
        phase != .idle
    }
}

enum ChatReducer {
    static func reduce(_ state: ChatStreamingState, _ event: StreamEvent) -> ChatStreamingState {
        var next = state
        switch event {
        case .status(.thinking):
            next.phase = .thinking
        case .claimed, .bubble, .photoIntent, .photo, .photoFailed, .userFactCandidate, .selfFactCandidate:
            break
        case .done(let responseId):
            next.responseId = responseId
        case .error:
            next.phase = .idle
        }
        return next
    }
}
