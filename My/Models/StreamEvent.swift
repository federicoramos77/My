import Foundation

/// Wire events for the streaming `chat` callable. Token-level streaming was
/// dropped in favour of complete bubbles: the server collects the full reply,
/// splits on blank lines, and emits one `.bubble` per message. The client
/// paces them with a typing indicator + per-bubble delay to simulate a human.
enum StreamEvent: Sendable, Equatable {
    case status(Status)
    case bubble(id: String, text: String)
    case done(responseId: String)
    case error(code: String, message: String)

    enum Status: String, Sendable {
        case thinking
    }
}

extension StreamEvent {
    init?(json: [String: Any]) {
        guard let type = json["type"] as? String else { return nil }
        switch type {
        case "status":
            guard let raw = json["value"] as? String,
                  let status = Status(rawValue: raw) else { return nil }
            self = .status(status)
        case "bubble":
            guard let id = json["id"] as? String,
                  let text = json["text"] as? String else { return nil }
            self = .bubble(id: id, text: text)
        case "done":
            guard let rid = json["responseId"] as? String else { return nil }
            self = .done(responseId: rid)
        case "error":
            let code = (json["code"] as? String) ?? "unknown"
            let message = (json["message"] as? String) ?? "Unknown error"
            self = .error(code: code, message: message)
        default:
            return nil
        }
    }
}
