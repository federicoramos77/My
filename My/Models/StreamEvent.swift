import Foundation

/// Wire events for the bubble-paced `chat` callable. Token-level streaming
/// was dropped in favour of complete bubbles: the server collects the full
/// reply, splits on blank lines, and emits one `.bubble` per message. The
/// client paces them with a typing indicator + per-bubble delay to simulate
/// a human.
///
/// `.userFactCandidate` events are emitted when the chat LLM identifies
/// something worth remembering about the **user** (their dog's name, where
/// they live). The client runs `MemoryRepository.addAutoCandidate` on each
/// one (dedup + cap eviction) and shows a subtle pill below the last bubble
/// for the ones that landed.
///
/// `.selfFactCandidate` events are emitted when the chat LLM commits to a
/// fact about the **persona itself** that wasn't in its backstory — an
/// invented anecdote, a stated preference, an in-progress life detail.
/// The client persists these into `PersonaSelfFactRepository` so future
/// chats stay consistent. There is **no pill** for these (hidden by design).
///
/// `.claimed` fires once, on the first server snapshot of the response doc:
/// from then on the server owns the turn and callable errors no longer matter.
enum StreamEvent: Sendable, Equatable {
    case status(Status)
    case claimed
    case bubble(id: String, text: String)
    case photoIntent(id: String, framing: PhotoFraming)
    case photo(id: String, base64: String, mimeType: String, scene: String?, framing: PhotoFraming)
    case photoFailed(id: String)
    case userFactCandidate(text: String, importance: Double)
    case selfFactCandidate(text: String, kind: SelfFactKind, importance: Double)
    case done(responseId: String)
    case error(code: String, message: String)

    enum Status: String, Sendable {
        case thinking
    }
}

/// How the persona framed a chat photo. `selfie` means the persona is in
/// frame and the reference image is attached for identity locking; `pov`
/// is a first-person view of what the persona is looking at, no reference.
enum PhotoFraming: String, Sendable, Codable, Equatable {
    case selfie
    case pov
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
            let framing = (json["framing"] as? String).flatMap(PhotoFraming.init(rawValue:)) ?? .selfie
            self = .photoIntent(id: id, framing: framing)
        case "photo":
            guard let id = json["id"] as? String,
                  let b64 = json["base64Image"] as? String,
                  let mime = json["mimeType"] as? String else { return nil }
            let framing = (json["framing"] as? String).flatMap(PhotoFraming.init(rawValue:)) ?? .selfie
            self = .photo(id: id, base64: b64, mimeType: mime, scene: json["scene"] as? String, framing: framing)
        case "photo_failed":
            guard let id = json["id"] as? String else { return nil }
            self = .photoFailed(id: id)
        case "user_fact_candidate":
            guard let text = json["text"] as? String else { return nil }
            self = .userFactCandidate(text: text, importance: FirestoreCoercion.double(json["importance"], fallback: 0.5))
        case "self_fact_candidate":
            guard let text = json["text"] as? String,
                  let kindRaw = json["kind"] as? String,
                  let kind = SelfFactKind(rawValue: kindRaw) else { return nil }
            self = .selfFactCandidate(
                text: text,
                kind: kind,
                importance: FirestoreCoercion.double(json["importance"], fallback: 0.5)
            )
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
