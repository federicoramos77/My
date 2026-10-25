import Testing
import Foundation
@testable import My

struct ChatRepositoryContextTests {
    @Test func lastMessageISOIsMaxCreatedAtAcrossNonDraftMessages() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000.375)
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

        let value = try #require(iso)
        let parsed = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value)
        #expect(abs(parsed.timeIntervalSince(newer.createdAt)) < 0.001)
    }

    @Test func lastMessageISOIsNilWhenOnlyDraftPresent() {
        let now = Date()
        let draft = ChatMessage.userDraft(text: "draft", now: now)

        let iso = ChatRepository.lastMessageISO(in: [draft], excludingId: draft.id)

        #expect(iso == nil)
    }
}
