import Testing
import Foundation
@testable import My

/// `lastMessageISO` on the chat request is the persona's last reply before
/// the turn, built by `ChatTurn.lastReplyISO(before:in:)`.
struct ChatRepositoryContextTests {
    private static func message(
        _ id: String,
        _ role: ChatMessage.Role,
        _ status: ChatMessage.Status,
        at date: Date
    ) -> ChatMessage {
        ChatMessage(id: id, role: role, text: id, createdAt: date, clientCreatedAt: date, status: status, meta: nil)
    }

    @Test func lastReplyISOIsNewestAssistantReplyBeforeTheTurn() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000.375)
        let olderReply = Self.message("a1", .assistant, .sent, at: now.addingTimeInterval(-3600))
        let newerReply = Self.message("a2", .assistant, .sent, at: now.addingTimeInterval(-300))
        let laterUserMessage = Self.message("u1", .user, .sent, at: now.addingTimeInterval(-200))
        let draft = Self.message("q1", .user, .queued, at: now)
        let messages = [olderReply, newerReply, laterUserMessage, draft]
        let turn = try #require(ChatTurn.pending(in: messages))

        let iso = ChatTurn.lastReplyISO(before: turn, in: messages)

        let value = try #require(iso)
        let parsed = try Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(value)
        #expect(abs(parsed.timeIntervalSince(newerReply.createdAt)) < 0.001)
    }

    @Test func lastReplyISOIsNilWhenOnlyTheTurnIsPresent() throws {
        let draft = Self.message("q1", .user, .queued, at: Date())
        let turn = try #require(ChatTurn.pending(in: [draft]))

        #expect(ChatTurn.lastReplyISO(before: turn, in: [draft]) == nil)
    }
}
