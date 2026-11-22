import Testing
import Foundation
@testable import My

struct ChatTurnTests {
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private static func msg(
        _ id: String,
        _ role: ChatMessage.Role = .user,
        _ status: ChatMessage.Status = .sent,
        at offset: TimeInterval,
        failure: ChatMessage.Failure? = nil,
        imageData: Data? = nil
    ) -> ChatMessage {
        let date = t0.addingTimeInterval(offset)
        return ChatMessage(
            id: id,
            role: role,
            text: id,
            createdAt: date,
            clientCreatedAt: date,
            status: status,
            meta: nil,
            imageData: imageData,
            failure: failure
        )
    }

    @Test func pendingGroupsAllQueuedMessages() {
        let a = Self.msg("A", .user, .queued, at: 1)
        let b = Self.msg("B", .user, .queued, at: 2)
        let sent = Self.msg("S", .user, .sent, at: 0)

        let turn = ChatTurn.pending(in: [b, sent, a])

        #expect(turn?.id == "B")
        #expect(turn?.messageIds == ["A", "B"])
        #expect(ChatTurn.pending(in: [sent]) == nil)
    }

    @Test func historyExcludesCheckingAndFailed() {
        let checking = Self.msg("C", .user, .checking, at: 1)
        let failed = Self.msg("F", .user, .failed, at: 2)
        let queued = Self.msg("Q", .user, .queued, at: 3)
        let turn = ChatTurn.pending(in: [checking, failed, queued])!

        let ids = ChatTurn.history(for: turn, in: [checking, failed, queued]).map(\.id)

        #expect(ids == ["Q"])
    }

    @Test func historyEndsAtTurnEvenIfProactiveArrivedAfter() {
        let queued = Self.msg("Q", .user, .queued, at: 1)
        let proactive = Self.msg("P", .assistant, .sent, at: 2)
        let turn = ChatTurn.pending(in: [queued, proactive])!

        let history = ChatTurn.history(for: turn, in: [queued, proactive])

        #expect(history.last?.id == "Q")
        #expect(!history.contains { $0.id == "P" })
    }

    @Test func historyCappedAt60() {
        var messages = (0..<80).map { Self.msg("m\($0)", $0 % 2 == 0 ? .assistant : .user, .sent, at: Double($0)) }
        messages.append(Self.msg("Q", .user, .queued, at: 100))
        let turn = ChatTurn.pending(in: messages)!

        let history = ChatTurn.history(for: turn, in: messages)

        #expect(history.count == ChatHistoryWindow.maxTurns)
        #expect(history.last?.id == "Q")
        #expect(history.first?.id == "m21")
    }

    @Test func photoAndTextInSameTurnShipPhotoBytes() {
        let reply = Self.msg("R", .assistant, .sent, at: 0)
        let photo = Self.msg("P", .user, .queued, at: 1, imageData: Data([0x01, 0x02]))
        let text = Self.msg("T", .user, .queued, at: 2)
        let all = [reply, photo, text]
        let turn = ChatTurn.pending(in: all)!

        let entries = FirebaseChatStreamer.buildHistoryEntries(ChatTurn.history(for: turn, in: all))

        #expect(entries.count == 3)
        #expect(entries[1]["imageBase64"] as? String == Data([0x01, 0x02]).base64EncodedString())
        #expect(entries[2]["imageBase64"] == nil)
    }

    @Test func lastReplyISOUsesAssistantBeforeTurnStart() {
        let reply = Self.msg("R", .assistant, .sent, at: 0)
        let a = Self.msg("A", .user, .queued, at: 10)
        let b = Self.msg("B", .user, .queued, at: 20)
        let all = [reply, a, b]
        let turn = ChatTurn.pending(in: all)!

        let iso = ChatTurn.lastReplyISO(before: turn, in: all)

        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        #expect(iso == formatter.string(from: Self.t0))
        #expect(iso?.hasSuffix("Z") == true)
    }

    @Test func lastReplyISOIsNilWithoutEarlierAssistant() {
        let a = Self.msg("A", .user, .queued, at: 10)
        let later = Self.msg("L", .assistant, .sent, at: 20)
        let turn = ChatTurn.pending(in: [a, later])!

        #expect(ChatTurn.lastReplyISO(before: turn, in: [a, later]) == nil)
    }

    @Test func settledHistoryDropsPending() {
        let messages = [
            Self.msg("S", .user, .sent, at: 0),
            Self.msg("Sub", .user, .submitted, at: 1),
            Self.msg("Asst", .assistant, .sent, at: 2),
            Self.msg("Q", .user, .queued, at: 3),
            Self.msg("C", .user, .checking, at: 4),
            Self.msg("F", .user, .failed, at: 5),
        ]

        #expect(ChatTurn.settledHistory(messages).map(\.id) == ["S", "Sub", "Asst"])
    }

    @Test func revivableOnlyAfterLastAssistant() {
        let x = Self.msg("X", .user, .failed, at: 0, failure: .init(.handoff))
        let reply = Self.msg("R", .assistant, .sent, at: 1)
        let y = Self.msg("Y", .user, .failed, at: 2, failure: .init(.reply))

        #expect(ChatTurn.revivable(in: [x, reply, y]).map(\.id) == ["Y"])
    }

    @Test func revivableExcludesFlagged() {
        let flagged = Self.msg("F", .user, .failed, at: 1, failure: .init(.flagged))
        let moderation = Self.msg("M", .user, .failed, at: 2, failure: .init(.moderationUnavailable))

        #expect(ChatTurn.revivable(in: [flagged, moderation]).map(\.id) == ["M"])
    }

    @Test func unansweredTailMembership() {
        let before = Self.msg("B", .user, .sent, at: 0)
        let reply = Self.msg("R", .assistant, .sent, at: 1)
        let after = Self.msg("A", .user, .queued, at: 2)
        let all = [before, reply, after]

        #expect(!ChatTurn.isInUnansweredTail("B", in: all))
        #expect(ChatTurn.isInUnansweredTail("A", in: all))
        #expect(!ChatTurn.isInUnansweredTail("R", in: all))
        #expect(!ChatTurn.isInUnansweredTail("missing", in: all))
    }
}
