import Foundation
import SwiftData
import Testing
@testable import My

/// Regression coverage for the bug where the same assistant reply landed
/// twice in SwiftData after the user backgrounded mid-photo: the live
/// `FirebaseChatStreamer` path persisted bubble ids verbatim (lowercase
/// canonical UUIDs straight from Node's `crypto.randomUUID()` on the
/// server), while `ChatRepository.receiveChatRecovery` ran the same id
/// through `UUID(uuidString:)?.uuidString` — which uppercases. SwiftData's
/// `.unique` constraint on `ChatMessageEntity.id` is a case-sensitive
/// string key, so the two paths produced two rows for the same bubble.
///
/// The fix canonicalises the id at the stream-event boundary via
/// `FirebaseChatStreamer.canonicalBubbleId(_:)` so the live path and the
/// recovery path agree on the row key. The photo case is folded in too:
/// recovery now keys its photo row off the canonicalised intent id
/// instead of the legacy `"chat-recovery-photo-{responseId}"` derivation,
/// so a live photo + recovery photo collapse to one row as well.
@MainActor
struct ChatBubbleIdDedupTests {
    @MainActor
    private struct Harness {
        let container: ModelContainer
        let chatRepo: ChatRepository

        init() {
            self.container = ChatStore.makeInMemoryContainer()
            let chatStore = ChatStore(container: container)
            let memStore = MemoryStore(container: container)
            let selfStore = PersonaSelfFactStore(container: container)
            self.chatRepo = ChatRepository(
                store: chatStore,
                streamer: MockChatStreamer(),
                memories: MemoryRepository(store: memStore),
                personaSelfFacts: PersonaSelfFactRepository(store: selfStore)
            )
        }
    }

    /// Idempotence of the helper — lowercase and uppercase forms of the
    /// same UUID collapse to a single canonical key, while non-UUID strings
    /// pass through unchanged. This is what makes the dedup work without
    /// requiring the server to change its wire format.
    @Test func canonicalBubbleIdNormalisesCase() {
        let lower = "5e2a3a4b-c6d7-4e89-9012-3456789abcde"
        let upper = lower.uppercased()
        #expect(FirebaseChatStreamer.canonicalBubbleId(lower) == FirebaseChatStreamer.canonicalBubbleId(upper))
        // Non-UUID strings (e.g. legacy ids) must not be silently mangled.
        let nonUuid = "chat-recovery-photo-abc"
        #expect(FirebaseChatStreamer.canonicalBubbleId(nonUuid) == nonUuid)
    }

    /// Live-streamed bubble persisted, then orphan-doc recovery re-runs the
    /// same bubble through `receiveChatRecovery`. Pre-fix this left two
    /// rows (lowercase + uppercase). Post-fix the canonical key collapses
    /// them.
    @Test func liveAndRecoveryPersistSameBubbleOnce() throws {
        let serverBubbleId = "5e2a3a4b-c6d7-4e89-9012-3456789abcde"
        let harness = Harness()
        let now = Date()

        // What the streamer yields after the fix — the same value
        // `ChatViewModel.consumeAssistantStream` would hand to
        // `chat.append(ChatMessage(id:...))` on the live path.
        let liveId = FirebaseChatStreamer.canonicalBubbleId(serverBubbleId)
        harness.chatRepo.append(
            ChatMessage(
                id: liveId,
                role: .assistant,
                text: "hey, handsome",
                createdAt: now,
                clientCreatedAt: now,
                status: .sent,
                meta: nil
            )
        )

        // Recovery runs against the orphan doc where the bubble id is
        // still the raw lowercase server UUID.
        harness.chatRepo.receiveChatRecovery(
            responseId: "user-msg-1",
            bubbles: [
                ProactiveBubble(id: serverBubbleId, text: "hey, handsome", displayDelayMs: 0)
            ],
            image: nil,
            imageIntentId: nil,
            imageScene: nil,
            imageFraming: nil
        )

        let assistantTexts = harness.chatRepo.messages
            .filter { $0.role == .assistant }
            .map(\.text)
        #expect(assistantTexts == ["hey, handsome"])
    }

    /// Photo-bubble dedup. Pre-fix the live photo (raw intentId) and the
    /// recovery photo (`"chat-recovery-photo-{responseId}"`) had
    /// structurally-different ids and could not dedup at all. Post-fix
    /// both sides key off the canonical intentId.
    @Test func liveAndRecoveryPersistSamePhotoOnce() throws {
        let serverIntentId = "11111111-2222-3333-4444-555555555555"
        let harness = Harness()
        let now = Date()
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9]) // JPEG SOI/EOI sentinel

        // Live path persists the photo with the canonicalised intentId.
        let liveId = FirebaseChatStreamer.canonicalBubbleId(serverIntentId)
        harness.chatRepo.append(
            ChatMessage(
                id: liveId,
                role: .assistant,
                text: "",
                createdAt: now,
                clientCreatedAt: now,
                status: .sent,
                meta: nil,
                imageData: jpeg,
                imageMimeType: "image/jpeg",
                imageScene: "kitchen, late night",
                imageFraming: .selfie
            )
        )

        // Recovery fetches the orphan doc and replays the photo — same
        // intent id (lowercase) inside the doc, plus a scene+framing.
        harness.chatRepo.receiveChatRecovery(
            responseId: "user-msg-2",
            bubbles: [],
            image: ProactiveImage(data: jpeg, mimeType: "image/jpeg", caption: nil),
            imageIntentId: serverIntentId,
            imageScene: "kitchen, late night",
            imageFraming: .selfie
        )

        let photoRows = harness.chatRepo.messages.filter { $0.hasImage }
        #expect(photoRows.count == 1)
    }

    @Test func recoveryAfterLivePartialAddsPhotoOnce() async {
        let bubbleId = "5e2a3a4b-c6d7-4e89-9012-3456789abcde"
        let intentId = "11111111-2222-3333-4444-555555555555"
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let date = Date(timeIntervalSinceNow: -60)
        let user = ChatMessage(
            id: "u1",
            role: .user,
            text: "hello",
            createdAt: date,
            clientCreatedAt: date,
            status: .sent,
            meta: ChatMessage.Meta(kind: nil, responseId: "r")
        )
        let h = makeTurnHarness(seed: [user])
        h.chat.append(
            ChatMessage(
                id: bubbleId,
                role: .assistant,
                text: "hey",
                createdAt: date.addingTimeInterval(1),
                clientCreatedAt: date.addingTimeInterval(1),
                status: .sent,
                meta: nil
            )
        )

        h.chat.receiveChatRecovery(
            responseId: "r",
            bubbles: [ProactiveBubble(id: bubbleId, text: "hey", displayDelayMs: 0)],
            image: ProactiveImage(data: jpeg, mimeType: "image/jpeg", caption: nil),
            imageIntentId: intentId,
            imageScene: nil,
            imageFraming: nil
        )

        #expect(h.chat.messages.filter { $0.id == bubbleId }.count == 1)
        #expect(h.chat.messages.filter { $0.hasImage }.count == 1)
        #expect(h.chat.messages.first { $0.id == "u1" }?.status == .sent)
        #expect(h.coordinator.replyFailure == nil)
    }

    /// Back-compat: if a legacy recovery doc has no `intentId` field on
    /// its image (older cloud-function payloads), the recovery code falls
    /// back to the legacy `"chat-recovery-photo-{responseId}"` derivation
    /// so the photo still lands.
    @Test func recoveryPhotoFallsBackWhenIntentIdMissing() throws {
        let harness = Harness()
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])

        harness.chatRepo.receiveChatRecovery(
            responseId: "user-msg-3",
            bubbles: [],
            image: ProactiveImage(data: jpeg, mimeType: "image/jpeg", caption: nil),
            imageIntentId: nil,
            imageScene: nil,
            imageFraming: nil
        )

        let photoRows = harness.chatRepo.messages.filter { $0.hasImage }
        #expect(photoRows.count == 1)
        #expect(photoRows.first?.id == "chat-recovery-photo-user-msg-3")
    }
}
