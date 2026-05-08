import Foundation

struct ChatMessage: Identifiable, Hashable, Codable, Sendable {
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
    /// Persona-sent photo bytes. When non-nil, the bubble renders as an image
    /// instead of text. Stored on-device only — never uploaded.
    var imageData: Data?
    var imageMimeType: String?
    /// The scene description the persona "described" when sending this photo
    /// (e.g. "at my kitchen counter, soft morning light, mirror selfie"). Used
    /// to give the model memory of where the persona was in past photos so it
    /// stays consistent across turns. Photo bubbles render text-free; this is
    /// purely contextual data the next turn's history needs.
    var imageScene: String?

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
