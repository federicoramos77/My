import Foundation
import SwiftData
import Testing
@testable import My

@MainActor
struct ChatMessageDeliveryStateTests {
    @MainActor
    private struct Harness {
        let store: ChatStore
        let chatRepo: ChatRepository

        init() {
            let container = ChatStore.makeInMemoryContainer()
            store = ChatStore(container: container)
            chatRepo = ChatRepository(
                store: store,
                streamer: MockChatStreamer(),
                memories: MemoryRepository(store: MemoryStore(container: container)),
                personaSelfFacts: PersonaSelfFactRepository(store: PersonaSelfFactStore(container: container))
            )
        }
    }

    private func message(
        _ id: String,
        at offset: TimeInterval,
        role: ChatMessage.Role = .user,
        status: ChatMessage.Status = .checking
    ) -> ChatMessage {
        let date = Date(timeIntervalSince1970: 1_000_000 + offset)
        return ChatMessage(
            id: id,
            role: role,
            text: id,
            createdAt: date,
            clientCreatedAt: date,
            status: status,
            meta: nil
        )
    }

    @Test func failureRawValueRoundTrips() {
        #expect(ChatMessage.Failure(.handoff, code: "offline").rawValue == "handoff:offline")
        #expect(ChatMessage.Failure(.reply).rawValue == "reply")
        #expect(ChatMessage.Failure(rawValue: "handoff:offline") == ChatMessage.Failure(.handoff, code: "offline"))
        #expect(ChatMessage.Failure(rawValue: "reply")?.code == nil)
        #expect(ChatMessage.Failure(rawValue: "bogus") == nil)
    }

    @Test func legacySendingUserRowDecodesAsUndelivered() {
        let entity = ChatMessageEntity(
            id: "x", roleRaw: "user", text: "hi",
            createdAt: .now, clientCreatedAt: .now, statusRaw: "sending"
        )
        let decoded = entity.toMessage()
        #expect(decoded.status == .failed)
        #expect(decoded.failure == ChatMessage.Failure(.moderationUnavailable))
    }

    @Test func legacySendingAssistantRowDecodesAsSent() {
        let entity = ChatMessageEntity(
            id: "x", roleRaw: "assistant", text: "hi",
            createdAt: .now, clientCreatedAt: .now, statusRaw: "sending"
        )
        let decoded = entity.toMessage()
        #expect(decoded.status == .sent)
        #expect(decoded.failure == nil)
    }

    @Test func checkingRoundTripsThroughUpsertAndReload() throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        try store.upsert(message("a", at: 0, status: .checking))

        let loaded = try #require(try ChatStore(container: store.container).loadAll().first)
        #expect(loaded.status == .checking)
    }

    @Test func recoveryKeepsTheDatesOfBubblesAlreadyShown() throws {
        let h = Harness()
        let seen = message("B1", at: 10, role: .assistant, status: .sent)
        h.chatRepo.append(message("A", at: 0, status: .submitted))
        h.chatRepo.append(seen)
        h.chatRepo.append(message("C", at: 20))

        h.chatRepo.receiveChatRecovery(
            responseId: "A",
            bubbles: [
                ProactiveBubble(id: "B1", text: "B1", displayDelayMs: 0),
                ProactiveBubble(id: "B2", text: "B2", displayDelayMs: 0),
            ],
            image: nil,
            imageIntentId: nil,
            imageScene: nil,
            imageFraming: nil
        )

        let b1 = try #require(h.chatRepo.messages.first { $0.id == "B1" })
        let b2 = try #require(h.chatRepo.messages.first { $0.id == "B2" })
        #expect(b1.createdAt == seen.createdAt)
        #expect(b1.clientCreatedAt == seen.clientCreatedAt)
        #expect(b2.createdAt > seen.createdAt.addingTimeInterval(10))
        #expect(try h.store.loadAll().map(\.id) == ["A", "B1", "C", "B2"])
    }

    @Test func legacyFailedWithoutReasonDecodesAsModerationUnavailable() {
        let entity = ChatMessageEntity(
            id: "x", roleRaw: "user", text: "hi",
            createdAt: .now, clientCreatedAt: .now, statusRaw: "failed"
        )
        let decoded = entity.toMessage()
        #expect(decoded.status == .failed)
        #expect(decoded.failure == ChatMessage.Failure(.moderationUnavailable))
    }

    @Test(arguments: [
        ChatMessage.Failure(.moderationUnavailable),
        ChatMessage.Failure(.handoff, code: "offline"),
        ChatMessage.Failure(.reply, code: "model_error"),
        ChatMessage.Failure(.flagged),
    ])
    func failureRoundTripsThroughUpsertAndReload(failure: ChatMessage.Failure) throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        var failed = message("a", at: 0, status: .failed)
        failed.failure = failure

        try store.upsert(failed)

        let loaded = try #require(try ChatStore(container: store.container).loadAll().first)
        #expect(loaded.status == .failed)
        #expect(loaded.failure == failure)
    }

    @Test func setDeliveryPersistsStatusFailureAndTurnId() throws {
        let h = Harness()
        h.chatRepo.append(message("a", at: 0))
        h.chatRepo.append(message("b", at: 1))

        let failure = ChatMessage.Failure(.reply, code: "model_error")
        h.chatRepo.setDelivery(ids: ["a", "b"], status: .failed, failure: failure, responseId: "b")

        let fresh = ChatStore(container: h.store.container)
        let loaded = try fresh.loadAll()
        #expect(loaded.map(\.status) == [.failed, .failed])
        #expect(loaded.map(\.failure) == [failure, failure])
        #expect(loaded.map { $0.meta?.responseId } == ["b", "b"])
        #expect(h.chatRepo.messages.map(\.status) == [.failed, .failed])
        #expect(h.chatRepo.messages.map { $0.meta?.responseId } == ["b", "b"])
    }

    @Test func setDeliveryWithNilResponseIdKeepsExistingTurnId() throws {
        let h = Harness()
        var m = message("a", at: 0)
        m.meta = .init(kind: nil, responseId: "turn-1")
        h.chatRepo.append(m)

        h.chatRepo.setDelivery(ids: ["a"], status: .queued)

        #expect(h.chatRepo.messages[0].status == .queued)
        #expect(h.chatRepo.messages[0].failure == nil)
        #expect(h.chatRepo.messages[0].meta?.responseId == "turn-1")
        #expect(try h.store.loadAll()[0].meta?.responseId == "turn-1")
    }

    @Test func setDeliveryStoresFailureOnlyWhenFailed() throws {
        let h = Harness()
        h.chatRepo.append(message("a", at: 0))

        h.chatRepo.setDelivery(ids: ["a"], status: .queued, failure: ChatMessage.Failure(.handoff, code: "offline"))

        #expect(h.chatRepo.messages[0].failure == nil)
        #expect(try ChatStore(container: h.store.container).loadAll()[0].failure == nil)
    }

    @Test func moveToBottomReordersAfterNewerMessages() throws {
        let h = Harness()
        h.chatRepo.append(message("a", at: 0))
        h.chatRepo.append(message("b", at: 10, role: .assistant, status: .sent))
        h.chatRepo.append(message("c", at: 20, role: .assistant, status: .sent))

        let now = Date(timeIntervalSince1970: 1_000_100)
        h.chatRepo.moveToBottom(id: "a", now: now)

        #expect(h.chatRepo.messages.map(\.id) == ["b", "c", "a"])
        #expect(h.chatRepo.messages.last?.createdAt == now)
        #expect(h.chatRepo.messages.last?.clientCreatedAt == now)
        #expect(try h.store.loadAll().map(\.id) == ["b", "c", "a"])
    }
}
