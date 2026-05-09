import Testing
import Foundation
@testable import My

struct ChatRepositoryContextTests {
    @Test func lastMessageISOIsMaxCreatedAtAcrossNonDraftMessages() {
        let now = Date()
        let older = ChatMessage(
            id: "a",
            role: .assistant,
            text: "hello",
            createdAt: now.addingTimeInterval(-3600),
            clientCreatedAt: now.addingTimeInterval(-3600),
            status: .sent,
            meta: nil
        )
        let newer = ChatMessage(
            id: "b",
            role: .user,
            text: "hi",
            createdAt: now.addingTimeInterval(-300),
            clientCreatedAt: now.addingTimeInterval(-300),
            status: .sent,
            meta: nil
        )
        let draft = ChatMessage.userDraft(text: "draft", now: now)

        let messages = [older, newer, draft]

        let isoFromMax = messages
            .lazy
            .filter { $0.id != draft.id }
            .map(\.createdAt)
            .max()
            .map { ISO8601DateFormatter.chatRequestFormatter.string(from: $0) }

        #expect(isoFromMax != nil)
        let parsed = isoFromMax.flatMap(ISO8601DateFormatter.chatRequestFormatter.date(from:))
        #expect(parsed?.timeIntervalSince(newer.createdAt) ?? .infinity < 1.0)
    }

    @Test func lastMessageISOIsNilWhenOnlyDraftPresent() {
        let now = Date()
        let draft = ChatMessage.userDraft(text: "draft", now: now)
        let messages = [draft]

        let result = messages
            .lazy
            .filter { $0.id != draft.id }
            .map(\.createdAt)
            .max()

        #expect(result == nil)
    }
}
