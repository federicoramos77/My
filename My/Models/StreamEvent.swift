import Foundation

/// Wire events for the streaming `chat` callable. Token-level streaming was
/// dropped in favour of complete bubbles: the server collects the full reply,
/// splits on blank lines, and emits one `.bubble` per message. The client
/// paces them with a typing indicator + per-bubble delay to simulate a human.
///
/// `.memoryCandidate` events are emitted after the bubbles when the server's
/// extractor finds something worth remembering about the user. The client
/// runs `MemoryRepository.addAutoCandidate` on each one (which applies dedup
/// + cap-50 importance eviction) and shows a subtle pill below the last
/// bubble for the ones that actually got persisted.
enum StreamEvent: Sendable, Equatable {
    case status(Status)
    case bubble(id: String, text: String)
    case photoIntent(id: String)
    case photo(id: String, base64: String, mimeType: String, scene: String?)
    case photoFailed(id: String)
    case memoryCandidate(text: String, importance: Double)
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
            self = .bubble(id: id, text: text.chatSafe)
        case "photo_intent":
            guard let id = json["id"] as? String else { return nil }
            self = .photoIntent(id: id)
        case "photo":
            guard let id = json["id"] as? String,
                  let b64 = json["base64Image"] as? String,
                  let mime = json["mimeType"] as? String else { return nil }
            self = .photo(id: id, base64: b64, mimeType: mime, scene: json["scene"] as? String)
        case "photo_failed":
            guard let id = json["id"] as? String else { return nil }
            self = .photoFailed(id: id)
        case "memory_candidate":
            guard let text = json["text"] as? String else { return nil }
            let importance: Double
            if let n = json["importance"] as? Double {
                importance = n
            } else if let n = json["importance"] as? Int {
                importance = Double(n)
            } else {
                importance = 0.5
            }
            self = .memoryCandidate(text: text, importance: importance)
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
