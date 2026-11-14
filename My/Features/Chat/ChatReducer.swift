import Foundation

/// Drives the streaming-draft cell shown beneath the persisted message list.
/// Pure value type, deterministic — easy to unit test.
///
/// The persona's reply isn't streamed token-by-token any more: the server
/// emits complete bubbles, and the view model paces playback locally. So the
/// only phase the UI needs to render between messages is "typing indicator
/// visible", which we call `.thinking` regardless of whether we're waiting
/// on the server or pacing the next bubble.
struct ChatStreamingState: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case idle
        case thinking
        case sendingPhoto
        case error(message: String)
    }

    var phase: Phase = .idle
    var responseId: String?

    var isActive: Bool {
        switch phase {
        case .idle: return false
        case .thinking, .sendingPhoto, .error: return true
        }
    }

    var isStreamInFlight: Bool {
        switch phase {
        case .thinking, .sendingPhoto: return true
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
        case .claimed:
            break
        case .bubble, .photoIntent, .photo, .photoFailed:
            // Bubble and photo phase transitions are paced by the view model
            // around typing delays; the reducer stays out of it.
            break
        case .userFactCandidate, .selfFactCandidate:
            // Fact persistence happens in the view model so the reducer can
            // stay a pure value transform with no repository handles.
            break
        case .done(let responseId):
            next.responseId = responseId
        case .error(_, let message):
            next.phase = .error(message: message)
        }
        return next
    }

    static func reset() -> ChatStreamingState { ChatStreamingState() }
}
