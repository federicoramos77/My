import Foundation

struct ChatMessage: Identifiable, Hashable, Codable, Sendable {
    static let defaultImageMimeType = "image/jpeg"

    enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    enum Status: String, Codable, Sendable {
        case sending
        case sent
        case failed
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

    var hasImage: Bool { imageData != nil }
}

extension ChatMessage {
    static func userDraft(text: String, now: Date = .init()) -> ChatMessage {
        ChatMessage(
            id: UUID().uuidString,
            role: .user,
            text: text,
            createdAt: now,
            clientCreatedAt: now,
            status: .sending,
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
            status: .sending,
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
            status: .sending,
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
