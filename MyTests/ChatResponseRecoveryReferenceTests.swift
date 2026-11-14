import Foundation
import Testing
@testable import My

@MainActor
struct ChatResponseRecoveryReferenceTests {
    private static let t0 = Date(timeIntervalSinceNow: -3_600)

    private func userMessage(
        _ id: String,
        _ status: ChatMessage.Status = .submitted,
        at offset: TimeInterval = 0,
        responseId: String? = nil
    ) -> ChatMessage {
        let date = Self.t0.addingTimeInterval(offset)
        return ChatMessage(
            id: id,
            role: .user,
            text: id,
            createdAt: date,
            clientCreatedAt: date,
            status: status,
            meta: responseId.map { ChatMessage.Meta(kind: nil, responseId: $0) }
        )
    }

    private func parsed(responseId: String, bubbles: [String]) -> ChatResponseRecoveryRepository.ParsedResponse {
        .init(
            responseId: responseId,
            bubbles: bubbles.map { ProactiveBubble(id: UUID().uuidString, text: $0, displayDelayMs: 0) },
            image: nil,
            imageIntentId: nil,
            imageScene: nil,
            imageFraming: nil,
            isComplete: true
        )
    }

    @Test func recoveredTurnIsNotResubmitted() async {
        let a = userMessage("A", .submitted, responseId: "A")
        let h = makeTurnHarness(seed: [a])
        let recovery = ChatResponseRecoveryRepository(chat: h.chat)

        recovery.deliver(parsed(responseId: a.id, bubbles: ["hi"]), responseId: a.id)

        #expect(h.chat.messages.first { $0.id == a.id }?.status == .sent)
        #expect(h.chat.messages.contains { $0.role == .assistant && $0.text == "hi" })

        await h.coordinator.reconcile()

        #expect(h.streamer.kickoffs.isEmpty)
        #expect(h.streamer.attaches.isEmpty)
    }

    @Test func deliveryMarksEveryReferencingMessageSent() {
        let a = userMessage("A", .submitted, at: 0, responseId: "B")
        let b = userMessage("B", .submitted, at: 1, responseId: "B")
        let other = userMessage("C", .queued, at: 2, responseId: "C")
        let h = makeTurnHarness(seed: [a, b, other])
        let recovery = ChatResponseRecoveryRepository(chat: h.chat)

        recovery.deliver(parsed(responseId: "B", bubbles: ["hi"]), responseId: "B")

        let statuses = Dictionary(uniqueKeysWithValues: h.chat.messages.filter { $0.role == .user }.map { ($0.id, $0.status) })
        #expect(statuses == ["A": .sent, "B": .sent, "C": .queued])
    }

    @Test func referencedByTurnId() {
        let messages = [userMessage("A", responseId: "T")]
        #expect(ChatResponseRecoveryRepository.isReferenced(responseId: "T", in: messages))
    }

    @Test func referencedByLegacyMessageId() {
        let messages = [userMessage("T", responseId: nil)]
        #expect(ChatResponseRecoveryRepository.isReferenced(responseId: "T", in: messages))
    }

    @Test func unreferencedWhenFolded() {
        let messages = [userMessage("T", responseId: "newer")]
        #expect(!ChatResponseRecoveryRepository.isReferenced(responseId: "T", in: messages))
    }

    @Test func assistantMessagesNeverReference() {
        let assistant = ChatMessage(
            id: "T",
            role: .assistant,
            text: "",
            createdAt: Self.t0,
            clientCreatedAt: Self.t0,
            status: .sent,
            meta: ChatMessage.Meta(kind: nil, responseId: "T")
        )
        #expect(!ChatResponseRecoveryRepository.isReferenced(responseId: "T", in: [assistant]))
    }
}
