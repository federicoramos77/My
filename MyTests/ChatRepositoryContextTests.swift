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

        let iso = ChatRepository.lastMessageISO(in: [older, newer, draft], excludingId: draft.id)

        #expect(iso != nil)
        let parsed = iso.flatMap(ISO8601DateFormatter.chatRequestFormatter.date(from:))
        #expect(parsed?.timeIntervalSince(newer.createdAt) ?? .infinity < 1.0)
    }

    @Test func lastMessageISOIsNilWhenOnlyDraftPresent() {
        let now = Date()
        let draft = ChatMessage.userDraft(text: "draft", now: now)

        let iso = ChatRepository.lastMessageISO(in: [draft], excludingId: draft.id)

        #expect(iso == nil)
    }
}
