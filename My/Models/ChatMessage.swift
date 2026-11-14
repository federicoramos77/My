import Foundation

struct ChatMessage: Identifiable, Hashable, Codable, Sendable {
    static let defaultImageMimeType = "image/jpeg"

    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    enum Status: String, Codable, Sendable {
        case checking = "sending"
        case queued
        case submitted
        case sent
        case failed
    }

    struct Failure: Hashable, Codable, Sendable {
        enum Category: String, Codable, Sendable {
            case moderationUnavailable
            case handoff
            case reply
            case flagged
        }

        let category: Category
        let code: String?

        init(_ category: Category, code: String? = nil) {
            self.category = category
            self.code = code
        }

        init?(rawValue: String) {
            let parts = rawValue.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            guard let head = parts.first, let category = Category(rawValue: String(head)) else { return nil }
            self.category = category
            self.code = parts.count > 1 ? String(parts[1]) : nil
        }

        var rawValue: String {
            code.map { "\(category.rawValue):\($0)" } ?? category.rawValue
        }
    }

    struct Meta: Codable, Hashable, Sendable {
        var kind: String?
        var responseId: String?

        var isProactive: Bool { kind == "proactive" }
    }

    let id: String
    let role: Role
    var text: String
    var createdAt: Date
    var clientCreatedAt: Date
    var status: Status
    var meta: Meta?
    /// Stored on-device only — never persisted to Firestore or Storage. User
    /// photos ride the chat callable in-flight so the model can react, but the
    /// bytes never leave the device for storage.
    var imageData: Data?
    var imageMimeType: String?
    /// Scene description the persona "described" when sending this photo,
    /// replayed on future turns so location/setting stays consistent (photo
    /// bubbles render text-free, so without this the model has no memory of
    /// where it was).
    var imageScene: String?
    /// Which framing the persona requested for this photo. Persisted so a
    /// regenerate replays the same path (selfie → reference attached;
    /// pov → no reference). Defaults to .selfie for back-compat with
    /// messages stored before this field landed.
    var imageFraming: PhotoFraming?
    var failure: Failure? = nil

    var hasImage: Bool { imageData != nil }

    /// Collapsed text projection used when this message ships in a chat-
    /// history wire payload (chat callable, proactive bundle). Photo
    /// bubbles render text-free in the UI, so without expanding them here
    /// the LLM sees an empty turn where a photo went. The assistant's
    /// `imageScene` is replayed so the persona keeps memory of where it
    /// was; user photos collapse to a bare placeholder because we don't
    /// snapshot the user's scene.
    nonisolated var historyText: String {
        guard imageData != nil else { return text }
        let placeholder: String
        if role == .assistant,
           let scene = imageScene?.trimmingCharacters(in: .whitespacesAndNewlines),
           !scene.isEmpty {
            placeholder = "[I sent a photo: \(scene)]"
        } else {
            placeholder = "[I sent a photo]"
        }
        return text.isEmpty ? placeholder : "\(text)\n\(placeholder)"
    }
}

extension ChatMessage {
    static func userDraft(text: String, now: Date = .init()) -> ChatMessage {
        ChatMessage(
            id: UUID().uuidString,
            role: .user,
            text: text,
            createdAt: now,
            clientCreatedAt: now,
            status: .checking,
            meta: nil
        )
    }

    static func userPhotoDraft(
        jpegData: Data,
        mimeType: String = ChatMessage.defaultImageMimeType,
        now: Date = .init()
    ) -> ChatMessage {
        ChatMessage(
            id: UUID().uuidString,
            role: .user,
            text: "",
            createdAt: now,
            clientCreatedAt: now,
            status: .checking,
            meta: nil,
            imageData: jpegData,
            imageMimeType: mimeType
        )
    }

    static func assistantDraft(id: String = UUID().uuidString, now: Date = .init()) -> ChatMessage {
        ChatMessage(
            id: id,
            role: .assistant,
            text: "",
            createdAt: now,
            clientCreatedAt: now,
            status: .checking,
            meta: nil
        )
    }
}

#if DEBUG
extension ChatMessage {
    static let previewIncoming = ChatMessage(
        id: "p1",
        role: .assistant,
        text: "hey! how's your morning going?",
        createdAt: Date().addingTimeInterval(-180),
        clientCreatedAt: Date().addingTimeInterval(-180),
        status: .sent,
        meta: nil
    )

    static let previewOutgoing = ChatMessage(
        id: "p2",
        role: .user,
        text: "honestly pretty slow, just got coffee",
        createdAt: Date().addingTimeInterval(-120),
        clientCreatedAt: Date().addingTimeInterval(-120),
        status: .sent,
        meta: nil
    )
}
#endif
