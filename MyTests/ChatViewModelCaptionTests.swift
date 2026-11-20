import Foundation
import Testing
@testable import My

@MainActor
private func makeViewModel(seed: [ChatMessage] = []) -> (vm: ChatViewModel, harness: TurnHarness) {
    let harness = makeTurnHarness(seed: seed)
    let vm = ChatViewModel(
        chat: harness.chat,
        persona: harness.persona,
        auth: AuthService.preview(),
        turns: harness.coordinator,
        quotaLedger: InMemoryChatQuotaLedger()
    )
    return (vm, harness)
}

private func userMessage(
    _ id: String,
    at offset: TimeInterval,
    status: ChatMessage.Status,
    failure: ChatMessage.Failure? = nil,
    responseId: String? = nil
) -> ChatMessage {
    let date = Date(timeIntervalSince1970: 1_700_000_000 + offset)
    return ChatMessage(
        id: id,
        role: .user,
        text: "message \(id)",
        createdAt: date,
        clientCreatedAt: date,
        status: status,
        meta: responseId.map { ChatMessage.Meta(responseId: $0) },
        failure: failure
    )
}

@MainActor
private func status(_ id: String, in chat: ChatRepository) -> ChatMessage.Status? {
    chat.messages.first { $0.id == id }?.status
}

@MainActor
struct ChatViewModelCaptionTests {
    private typealias Failure = ChatMessage.Failure

    @Test func onlyTheNewestHandoffFailureCarriesTheReason() {
        let older = userMessage("a", at: 0, status: .failed, failure: Failure(.handoff, code: "offline"))
        let newer = userMessage("b", at: 10, status: .failed, failure: Failure(.handoff, code: "offline"))
        let (vm, _) = makeViewModel(seed: [older, newer])

        #expect(vm.deliveryCaption(for: older) == "Not delivered")
        #expect(vm.deliveryCaption(for: newer) == "Not delivered: you're offline")
    }

    @Test func replyFailureShowsARowInsteadOfACaption() {
        let failed = userMessage("a", at: 0, status: .failed, failure: Failure(.reply, code: "model_error"), responseId: "a")
        let (vm, _) = makeViewModel(seed: [failed])

        #expect(vm.deliveryCaption(for: failed) == nil)
        #expect(vm.replyFailureRow?.afterMessageId == "a")
        #expect(vm.replyFailureRow?.text == "Mira couldn't reply")
        #expect(vm.replyFailureRow?.canRetry == true)
    }

    @Test func dailyCapReplyRowOffersNoRetry() {
        let failed = userMessage("a", at: 0, status: .failed, failure: Failure(.reply, code: "daily_message_limit"), responseId: "a")
        let (vm, _) = makeViewModel(seed: [failed])

        #expect(vm.replyFailureRow?.text == "Mira is taking a break. Try again tomorrow.")
        #expect(vm.replyFailureRow?.canRetry == false)
    }

    @Test func pendingSettledAndFlaggedMessagesHaveNoCaption() {
        let queued = userMessage("q", at: 0, status: .queued)
        let checking = userMessage("c", at: 1, status: .checking)
        let sent = userMessage("s", at: 2, status: .sent)
        let flagged = userMessage("f", at: 3, status: .failed, failure: Failure(.flagged))
        let (vm, _) = makeViewModel(seed: [queued, checking, sent, flagged])

        #expect(vm.deliveryCaption(for: queued) == nil)
        #expect(vm.deliveryCaption(for: checking) == nil)
        #expect(vm.deliveryCaption(for: sent) == nil)
        #expect(vm.deliveryCaption(for: flagged) == nil)
        #expect(vm.replyFailureRow == nil)
    }

    @Test func moderationUnavailableAndLegacyFailuresShowThePlainCaption() {
        let unavailable = userMessage("m", at: 0, status: .failed, failure: Failure(.moderationUnavailable))
        let legacy = userMessage("l", at: 1, status: .failed)
        let (vm, _) = makeViewModel(seed: [unavailable, legacy])

        #expect(vm.deliveryCaption(for: unavailable) == "Not delivered")
        #expect(vm.deliveryCaption(for: legacy) == "Not delivered")
    }

    @Test func retryResendsAnUndeliveredMessage() async {
        let failed = userMessage("a", at: 0, status: .failed, failure: Failure(.handoff, code: "offline"))
        let (vm, h) = makeViewModel(seed: [failed])

        vm.retry(messageId: "a")

        #expect(await eventually { status("a", in: h.chat) == .sent })
        #expect(h.streamer.kickoffs.map(\.turnId) == ["a"])
        #expect(vm.deliveryCaption(for: h.chat.messages[0]) == nil)
    }

    @Test func retryReplyClearsTheReplyFailureRow() async {
        let failed = userMessage("a", at: 0, status: .failed, failure: Failure(.reply, code: "stall"), responseId: "a")
        let (vm, h) = makeViewModel(seed: [failed])

        vm.retryReply()

        #expect(await eventually { status("a", in: h.chat) == .sent })
        #expect(vm.replyFailureRow == nil)
    }
}

@MainActor
struct ChatViewModelWiringTests {
    @Test func registersItselfAsTheComposer() {
        let h = makeTurnHarness()
        h.coordinator.composer = nil
        let vm = ChatViewModel(chat: h.chat, persona: h.persona, auth: AuthService.preview(), turns: h.coordinator)

        #expect(h.coordinator.composer === vm)
    }

    @Test func aDiscardedViewModelLeavesTheLiveComposerRegistered() {
        let h = makeTurnHarness()
        h.coordinator.composer = nil
        let live = ChatViewModel(chat: h.chat, persona: h.persona, auth: AuthService.preview(), turns: h.coordinator)

        _ = ChatViewModel(chat: h.chat, persona: h.persona, auth: AuthService.preview(), turns: h.coordinator)

        #expect(h.coordinator.composer === live)
    }

    @Test func theMountedViewModelReclaimsTheComposerOnBootstrap() async {
        let h = makeTurnHarness()
        h.coordinator.composer = nil
        let outgoing = ChatViewModel(chat: h.chat, persona: h.persona, auth: AuthService.preview(), turns: h.coordinator)
        let mounted = ChatViewModel(chat: h.chat, persona: h.persona, auth: AuthService.preview(), turns: h.coordinator)
        #expect(h.coordinator.composer === outgoing)

        await mounted.bootstrap()

        #expect(h.coordinator.composer === mounted)
    }

    @Test func streamingStateComesFromTheCoordinator() {
        let (vm, h) = makeViewModel()
        vm.composerText = "hey"
        #expect(vm.canSend)

        h.coordinator.setForPreview(streamingPhase: .thinking)

        #expect(vm.streamingState.phase == .thinking)
        #expect(!vm.canSend)
    }

    @Test func acknowledgingAFlagPutsTheTextBackAheadOfTheDraft() {
        let flagged = userMessage("f", at: 0, status: .failed, failure: ChatMessage.Failure(.flagged))
        let (vm, h) = makeViewModel(seed: [flagged])
        vm.moderationAlert = ModerationAlert(messageId: "f", originalText: "rejected", categories: [])
        vm.composerText = "follow-up"

        vm.acknowledgeModerationAlert()

        #expect(vm.composerText == "rejected\n\nfollow-up")
        #expect(vm.moderationAlert == nil)
        #expect(h.chat.messages.isEmpty)
    }
}
