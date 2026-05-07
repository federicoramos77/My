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
