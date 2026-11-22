import Foundation
import PersonalFirebase
import Testing
@testable import My

@MainActor
struct ChatTurnCoordinatorTests {
    private static let t0 = Date(timeIntervalSinceNow: -3_600)

    private func seeded(
        _ id: String,
        role: ChatMessage.Role = .user,
        _ status: ChatMessage.Status,
        at offset: TimeInterval,
        failure: ChatMessage.Failure? = nil,
        responseId: String? = nil
    ) -> ChatMessage {
        let date = Self.t0.addingTimeInterval(offset)
        var message = ChatMessage(
            id: id,
            role: role,
            text: id,
            createdAt: date,
            clientCreatedAt: date,
            status: status,
            meta: responseId.map { ChatMessage.Meta(kind: nil, responseId: $0) }
        )
        message.failure = failure
        return message
    }

    private func status(_ id: String, in chat: ChatRepository) -> ChatMessage.Status? {
        chat.messages.first { $0.id == id }?.status
    }

    private func failure(_ id: String, in chat: ChatRepository) -> ChatMessage.Failure? {
        chat.messages.first { $0.id == id }?.failure
    }

    /// Fails if a kickoff lands while `id` is still being moderated.
    private func kicksOffOnlyAfterModeration(
        of id: String,
        chat: ChatRepository,
        streamer: TurnScriptStreamer
    ) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(2)
        while status(id, in: chat) == .checking, ContinuousClock.now < deadline {
            guard streamer.kickoffs.isEmpty else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await eventually { streamer.kickoffs.count == 1 }
    }

    // MARK: - Turn formation

    @Test func burstOfTwoBubblesIsOneTurn() async {
        let h = makeTurnHarness()
        let a = ChatMessage.userDraft(text: "A")
        let b = ChatMessage.userDraft(text: "B", now: a.createdAt.addingTimeInterval(0.01))

        h.coordinator.send(a)
        h.coordinator.send(b)

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.turnId == b.id)
        let historyIds = h.streamer.kickoffs.first?.history.map(\.id) ?? []
        #expect(historyIds.contains(a.id))
        #expect(historyIds.contains(b.id))
        #expect(await eventually { status(a.id, in: h.chat) == .sent && status(b.id, in: h.chat) == .sent })
        #expect(h.streamer.kickoffs.count == 1)
    }

    @Test func composerDraftHoldsTheTurn() async {
        let h = makeTurnHarness()
        h.composer.hasPendingComposerDraft = true

        h.coordinator.send(.userDraft(text: "A"))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(h.streamer.kickoffs.isEmpty)

        h.composer.hasPendingComposerDraft = false
        #expect(await eventually { h.streamer.kickoffs.count == 1 })
    }

    @Test func openCameraIgnoresTheComposerCap() async {
        var timing = ChatTurnTiming.immediate
        timing.maxComposerWait = 0.05
        let h = makeTurnHarness(timing: timing)
        h.composer.isComposingPhoto = true

        h.coordinator.send(.userDraft(text: "A"))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(h.streamer.kickoffs.isEmpty)

        h.composer.isComposingPhoto = false
        #expect(await eventually { h.streamer.kickoffs.count == 1 })
    }

    @Test func photoWaitsForTextModerationInSameTurn() async throws {
        let h = makeTurnHarness()
        h.moderation.delay = 0.2
        let photo = ChatMessage.userPhotoDraft(jpegData: Data([0xFF, 0xD8, 0xFF]))
        let text = ChatMessage.userDraft(text: "look", now: photo.createdAt.addingTimeInterval(0.01))

        h.coordinator.send(photo)
        h.coordinator.send(text)

        #expect(await eventually { status(text.id, in: h.chat) == .sent })
        #expect(h.streamer.kickoffs.count == 1)
        let history = try #require(h.streamer.kickoffs.first?.history)
        #expect(Array(history.map(\.id).suffix(2)) == [photo.id, text.id])
        let photoIndex = try #require(history.firstIndex { $0.id == photo.id })
        let entries = FirebaseChatStreamer.buildHistoryEntries(history)
        #expect(entries[photoIndex]["imageBase64"] != nil)
    }

    // MARK: - Moderation

    @Test func secondSendDoesNotFailFirstBubble() async {
        let h = makeTurnHarness()
        h.moderation.delay = 0.2
        let a = ChatMessage.userDraft(text: "A")
        let b = ChatMessage.userDraft(text: "B", now: a.createdAt.addingTimeInterval(0.01))

        h.coordinator.send(a)
        h.coordinator.send(b)

        #expect(await eventually { status(a.id, in: h.chat) == .sent && status(b.id, in: h.chat) == .sent })
        #expect(failure(a.id, in: h.chat) == nil)
        #expect(failure(b.id, in: h.chat) == nil)
    }

    @Test func moderationOutageRetriesThenFails() async {
        let h = makeTurnHarness()
        h.moderation.results = [.failure(ModerationError.network)]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .failed })
        #expect(h.moderation.checkCount == 3)
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.moderationUnavailable))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(h.streamer.kickoffs.isEmpty)
    }

    @Test func flaggedShowsAlertAndNeverSends() async {
        let h = makeTurnHarness()
        h.moderation.results = [.failure(ModerationError.flagged(categories: ["harassment"]))]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { h.coordinator.moderationAlert != nil })
        #expect(h.coordinator.moderationAlert?.messageId == a.id)
        #expect(h.coordinator.moderationAlert?.categories == ["harassment"])
        #expect(status(a.id, in: h.chat) == .failed)
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.flagged))
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.streamer.kickoffs.isEmpty)

        #expect(h.coordinator.acknowledgeModerationAlert() == "A")
        #expect(h.coordinator.moderationAlert == nil)
        #expect(h.chat.messages.isEmpty)
    }

    @Test func cancelledModerationRetryNeverChecksAgain() async {
        var timing = ChatTurnTiming.immediate
        timing.moderationRetryDelays = [0.3, 0.3]
        let h = makeTurnHarness(timing: timing)
        h.moderation.results = [.failure(ModerationError.network)]

        h.coordinator.send(.userDraft(text: "A"))
        #expect(await eventually { h.moderation.checkCount == 1 })
        h.coordinator.cancelAll()
        try? await Task.sleep(for: .milliseconds(500))

        #expect(h.moderation.checkCount == 1)
    }

    // MARK: - Kickoff and delivery

    @Test func transientKickoffRetriesSameTurnThenFailsHandoff() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [
            .eventsThenThrow([], ChatHandoffError(underlying: NSError(domain: FunctionsErrorDomain, code: 14))),
        ]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .failed })
        #expect(h.streamer.kickoffs.count == 3)
        #expect(h.streamer.kickoffs.allSatisfy { $0.turnId == a.id })
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.handoff, code: "unavailable"))
        #expect(h.coordinator.streamingState.phase == .idle)
    }

    @Test func listenerErrorAfterClaimReattaches() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [.eventsThenThrow([.claimed], URLError(.networkConnectionLost))]
        h.streamer.attachScripts = [.reply(["hi"])]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { h.streamer.deletes == [a.id] })
        #expect(status(a.id, in: h.chat) == .sent)
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.attaches == [a.id])
    }

    @Test func stallWithoutBubblesFailsReply() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed])]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .failed })
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.reply, code: "stall"))
        #expect(h.coordinator.replyFailure?.afterMessageId == a.id)
        #expect(h.streamer.deletes.isEmpty)
        #expect(h.coordinator.streamingState.phase == .idle)
    }

    @Test func stallWithFinishedReplyReattachesAndDelivers() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed])]
        h.streamer.attachScripts = [.reply(["hi"])]
        let a = ChatMessage.userDraft(text: "A")
        h.streamer.states[a.id] = .done

        h.coordinator.send(a)

        #expect(await eventually { h.streamer.deletes == [a.id] })
        #expect(status(a.id, in: h.chat) == .sent)
        #expect(failure(a.id, in: h.chat) == nil)
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.attaches == [a.id])
    }

    @Test func stallBeforeClaimWithLiveReplyReattaches() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([])]
        h.streamer.attachScripts = [.reply(["hi"])]
        let a = ChatMessage.userDraft(text: "A")
        h.streamer.states[a.id] = .live

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .sent })
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.attaches == [a.id])
    }

    @Test func stallWhileOfflineReattachesClaimedTurn() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed])]
        h.streamer.attachScripts = [.reply(["hi"])]
        h.streamer.replyStateError = NSError(domain: FirestoreErrorDomain, code: 14)
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .sent })
        #expect(h.streamer.attaches == [a.id])
    }

    @Test func stallRechecksAreBounded() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed])]
        h.streamer.attachScripts = [.hang([])]
        let a = ChatMessage.userDraft(text: "A")
        h.streamer.states[a.id] = .live

        h.coordinator.send(a)

        #expect(await eventually(timeout: .seconds(3)) { status(a.id, in: h.chat) == .failed })
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.reply, code: "stall"))
        #expect(h.streamer.attaches == [a.id, a.id])
        #expect(h.coordinator.streamingState.phase == .idle)
    }

    @Test func finishedReplyStuckOnItsPhotoReattachesOnlyOnce() async {
        var timing = ChatTurnTiming.immediate
        timing.stallTimeout = 0.1
        let h = makeTurnHarness(timing: timing)
        let waitingOnPhoto = TurnScriptStreamer.Script.hang([.claimed, .photoIntent(id: "p", framing: .selfie)])
        h.streamer.kickoffScripts = [waitingOnPhoto]
        h.streamer.attachScripts = [waitingOnPhoto]
        let a = ChatMessage.userDraft(text: "A")
        h.streamer.states[a.id] = .done

        h.coordinator.send(a)

        #expect(await eventually(timeout: .seconds(3)) { status(a.id, in: h.chat) == .failed })
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.reply, code: "stall"))
        #expect(h.streamer.attaches == [a.id])
        #expect(h.coordinator.streamingState.phase == .idle)
    }

    @Test func partialReplyThenFailureStaysSent() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [
            .eventsThenThrow([.claimed, .bubble(id: "b1", text: "a")], URLError(.networkConnectionLost)),
        ]
        h.streamer.attachScripts = [.eventsThenThrow([], URLError(.networkConnectionLost))]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually {
            h.streamer.attaches.count == 3 && h.coordinator.streamingState.phase == .idle
        })
        #expect(status(a.id, in: h.chat) == .sent)
        #expect(h.coordinator.replyFailure == nil)
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.deletes.isEmpty)
        #expect(h.chat.messages.filter { $0.role == .assistant }.map(\.id) == ["b1"])
    }

    @Test func dailyCapIsAReplyFailure() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [.events([.error(code: "daily_message_limit", message: "x")])]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .failed })
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.reply, code: "daily_message_limit"))
        #expect(h.streamer.deletes == [a.id])
    }

    @Test func duplicateErrorKeepsTheFirstFailure() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [.events([
            .claimed,
            .error(code: "model_error", message: "x"),
            .error(code: "daily_message_limit", message: "y"),
        ])]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { status(a.id, in: h.chat) == .failed })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.reply, code: "model_error"))
        #expect(h.streamer.deletes == [a.id])
    }

    @Test func eventsAfterDoneAreIgnored() async {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [.events([
            .claimed,
            .bubble(id: "b1", text: "hi"),
            .done(responseId: "r"),
            .bubble(id: "b2", text: "late"),
            .error(code: "model_error", message: "x"),
        ])]
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)

        #expect(await eventually { h.streamer.deletes == [a.id] })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(status(a.id, in: h.chat) == .sent)
        #expect(h.chat.messages.filter { $0.role == .assistant }.map(\.id) == ["b1"])
        #expect(h.streamer.deletes == [a.id])
    }

    // MARK: - Retry

    @Test func rapidRetryTapsKickOffOnce() async {
        let a = seeded("A", .failed, at: 0, failure: .init(.handoff, code: "offline"), responseId: "A")
        let h = makeTurnHarness(seed: [a])

        h.coordinator.retry(messageId: "A")
        h.coordinator.retry(messageId: "A")
        h.coordinator.retry(messageId: "A")

        #expect(await eventually { status("A", in: h.chat) == .sent })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.kickoffs.first?.turnId == "A")
    }

    @Test func newSendRevivesFailedTail() async {
        let a = seeded("A", .failed, at: 0, failure: .init(.handoff, code: "offline"), responseId: "A")
        let h = makeTurnHarness(seed: [a])
        let b = ChatMessage.userDraft(text: "B")

        h.coordinator.send(b)

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.turnId == b.id)
        let historyIds = h.streamer.kickoffs.first?.history.map(\.id) ?? []
        #expect(historyIds.contains("A"))
        #expect(historyIds.contains(b.id))
        #expect(await eventually { status("A", in: h.chat) == .sent && status(b.id, in: h.chat) == .sent })
    }

    @Test func consentFailureIsModeratedAgainOnRetry() async {
        let h = makeTurnHarness()
        h.moderation.delay = 0.2
        let a = ChatMessage.userDraft(text: "A")
        h.coordinator.send(a)
        #expect(await eventually { h.moderation.checkCount == 1 })

        h.coordinator.consentChanged(granted: false)
        h.coordinator.consentChanged(granted: true)
        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.handoff, code: "consent"))

        h.coordinator.retry(messageId: a.id)

        #expect(status(a.id, in: h.chat) == .checking)
        #expect(await kicksOffOnlyAfterModeration(of: a.id, chat: h.chat, streamer: h.streamer))
        #expect(h.moderation.checkCount == 2)
        #expect(h.streamer.kickoffs.first?.turnId == a.id)
    }

    @Test func consentFailureIsModeratedAgainWhenRevivedBySend() async throws {
        let h = makeTurnHarness()
        h.moderation.delay = 0.2
        let a = ChatMessage.userDraft(text: "A")
        h.coordinator.send(a)
        #expect(await eventually { h.moderation.checkCount == 1 })

        h.coordinator.consentChanged(granted: false)
        h.coordinator.consentChanged(granted: true)
        let b = ChatMessage.userDraft(text: "B", now: a.createdAt.addingTimeInterval(0.01))
        h.coordinator.send(b)

        #expect(status(a.id, in: h.chat) == .checking)
        #expect(await kicksOffOnlyAfterModeration(of: a.id, chat: h.chat, streamer: h.streamer))
        #expect(h.moderation.checkCount == 3)
        let history = try #require(h.streamer.kickoffs.first?.history.map(\.id))
        #expect(Array(history.suffix(2)) == [a.id, b.id])
    }

    @Test func retryMovesOldFailureBelowNewerReplies() async throws {
        let a = seeded("A", .failed, at: 0, failure: .init(.handoff, code: "offline"), responseId: "A")
        let r = seeded("R", role: .assistant, .sent, at: 10)
        let h = makeTurnHarness(seed: [a, r])

        h.coordinator.retry(messageId: "A")

        let movedA = try #require(h.chat.messages.first { $0.id == "A" })
        let reply = try #require(h.chat.messages.first { $0.id == "R" })
        #expect(movedA.createdAt > reply.createdAt)
        #expect(h.chat.messages.last?.id == "A")
        #expect(movedA.status == .queued)
        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.history.map(\.id) == ["R", "A"])
    }

    @Test func retryAfterRelaunchWorks() async {
        let a = seeded("A", .failed, at: 0, failure: .init(.reply, code: "model_error"), responseId: "A")
        let h = makeTurnHarness(seed: [a])
        #expect(h.coordinator.replyFailure?.afterMessageId == "A")

        h.coordinator.retryReply()

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.turnId == "A")
        #expect(await eventually { status("A", in: h.chat) == .sent })
        #expect(h.coordinator.replyFailure == nil)
    }

    @Test func retryReplyKicksOffWithoutDebounce() async {
        var timing = ChatTurnTiming.immediate
        timing.preReplyDelay = 100...100
        let a = seeded("A", .failed, at: 0, failure: .init(.reply, code: "stall"), responseId: "A")
        let h = makeTurnHarness(timing: timing, seed: [a])

        h.coordinator.retryReply()

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.turnId == "A")
        #expect(await eventually { status("A", in: h.chat) == .sent })
        h.coordinator.cancelAll()
    }

    @Test func retryOfUndeliveredMessageKeepsDebounce() async {
        var timing = ChatTurnTiming.immediate
        timing.preReplyDelay = 100...100
        let a = seeded("A", .failed, at: 0, failure: .init(.handoff, code: "offline"), responseId: "A")
        let h = makeTurnHarness(timing: timing, seed: [a])

        h.coordinator.retry(messageId: "A")
        try? await Task.sleep(for: .milliseconds(200))

        #expect(status("A", in: h.chat) == .queued)
        #expect(h.streamer.kickoffs.isEmpty)
        h.coordinator.cancelAll()
    }

    // MARK: - Reconcile

    @Test func reconcileIsNoOpUntilLaunchRecoveryRan() async {
        let h = makeTurnHarness(
            seed: [seeded("S", .submitted, at: 0, responseId: "S"), seeded("A", .queued, at: 10)],
            launchRecovered: false
        )
        h.streamer.states["S"] = .done

        await h.coordinator.reconcile()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.streamer.attaches.isEmpty)
        #expect(h.streamer.kickoffs.isEmpty)
        #expect(status("S", in: h.chat) == .submitted)

        h.coordinator.markLaunchRecovered()
        await h.coordinator.reconcile()

        #expect(await eventually { status("S", in: h.chat) == .sent && status("A", in: h.chat) == .sent })
        #expect(h.streamer.attaches == ["S"])
        #expect(h.streamer.kickoffs.map(\.turnId) == ["A"])
    }

    @Test func reconcileSubmitsQueuedTurnOnce() async {
        let h = makeTurnHarness(seed: [seeded("A", .queued, at: 0)])

        async let first: Void = h.coordinator.reconcile()
        async let second: Void = h.coordinator.reconcile()
        _ = await (first, second)
        await h.coordinator.reconcile()

        #expect(await eventually { status("A", in: h.chat) == .sent })
        try? await Task.sleep(for: .milliseconds(100))
        #expect(h.streamer.kickoffs.count == 1)
    }

    @Test func queuedTurnWithLiveReplyAttachesInsteadOfKickingOff() async {
        let h = makeTurnHarness(seed: [seeded("A", .queued, at: 0, responseId: "X")])
        h.streamer.states["X"] = .live
        h.streamer.attachScripts = [.reply(["hi"])]

        await h.coordinator.reconcile()

        #expect(await eventually { h.streamer.deletes == ["X"] })
        #expect(status("A", in: h.chat) == .sent)
        #expect(h.streamer.kickoffs.isEmpty)
        #expect(h.streamer.attaches == ["X"])
    }

    @Test func queuedTurnWithErroredReplyKicksOffAgain() async {
        let h = makeTurnHarness(seed: [seeded("A", .queued, at: 0, responseId: "X")])
        h.streamer.states["X"] = .errored

        await h.coordinator.reconcile()

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.clears == ["X"])
        #expect(h.streamer.kickoffs.first?.turnId == "A")
        #expect(await eventually { status("A", in: h.chat) == .sent })
    }

    @Test func queuedTurnWithStaleReplyKicksOffWithoutClearing() async {
        let h = makeTurnHarness(seed: [seeded("A", .queued, at: 0, responseId: "X")])
        h.streamer.states["X"] = .reclaimable

        await h.coordinator.reconcile()

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.clears.isEmpty)
    }

    @Test func submittedTurnReattaches() async {
        let h = makeTurnHarness(seed: [seeded("A", .submitted, at: 0, responseId: "A")])
        h.streamer.states["A"] = .live
        h.streamer.attachScripts = [.reply(["hi"])]

        await h.coordinator.reconcile()

        #expect(await eventually { status("A", in: h.chat) == .sent })
        #expect(h.streamer.attaches == ["A"])
        #expect(h.streamer.kickoffs.isEmpty)
    }

    @Test(arguments: [ReplyDocState.missing, .errored, .reclaimable])
    func submittedTurnWithMissingDocFailsReply(docState: ReplyDocState) async {
        let h = makeTurnHarness(seed: [seeded("A", .submitted, at: 0, responseId: "A")])
        h.streamer.states["A"] = docState

        await h.coordinator.reconcile()

        #expect(failure("A", in: h.chat) == ChatMessage.Failure(.reply, code: "lost"))
        #expect(h.streamer.attaches.isEmpty)
        #expect(h.streamer.kickoffs.isEmpty)
    }

    @Test func recoveryDeliveredTurnIsNotFailedByAttach() async {
        let h = makeTurnHarness(seed: [seeded("A", .submitted, at: 0, responseId: "A")])
        h.streamer.states["A"] = .done
        h.streamer.attachScripts = [.hang([]), .events([])]

        await h.coordinator.reconcile()
        #expect(await eventually { h.streamer.attaches == ["A"] })

        ChatResponseRecoveryRepository(chat: h.chat).deliver(
            .init(
                responseId: "A",
                bubbles: [ProactiveBubble(id: "r1", text: "hi", displayDelayMs: 0)],
                image: nil,
                imageIntentId: nil,
                imageScene: nil,
                imageFraming: nil,
                isComplete: true,
                isError: false,
                errorCode: nil
            ),
            responseId: "A"
        )
        h.streamer.releaseHang(with: [])

        #expect(await eventually {
            h.streamer.attaches.count == 4 && h.coordinator.streamingState.phase == .idle
        })
        #expect(status("A", in: h.chat) == .sent)
        #expect(failure("A", in: h.chat) == nil)
        #expect(h.coordinator.replyFailure == nil)

        h.coordinator.retryReply()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.streamer.kickoffs.isEmpty)
    }

    @Test func reconcileOfflineStillAttachesSubmittedTurn() async {
        let h = makeTurnHarness(seed: [seeded("A", .submitted, at: 0, responseId: "A")])
        h.streamer.replyStateError = NSError(domain: FirestoreErrorDomain, code: 14)
        h.streamer.attachScripts = [.hang([])]

        await h.coordinator.reconcile()
        #expect(await eventually { h.streamer.attaches == ["A"] })

        let b = ChatMessage.userDraft(text: "B")
        h.coordinator.send(b)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(status(b.id, in: h.chat) == .queued)
        #expect(h.streamer.kickoffs.isEmpty)

        h.streamer.releaseHang(with: [.bubble(id: "r1", text: "hi"), .done(responseId: "A")])

        #expect(await eventually { h.streamer.kickoffs.count == 1 })
        #expect(h.streamer.kickoffs.first?.turnId == b.id)
        #expect(status("A", in: h.chat) == .sent)
    }

    @Test func offlineAtRelaunchFailsHandoffNotForever() async {
        let h = makeTurnHarness(seed: [seeded("A", .queued, at: 0, responseId: "X")])
        h.streamer.replyStateError = URLError(.notConnectedToInternet)

        await h.coordinator.reconcile()

        #expect(await eventually { status("A", in: h.chat) == .failed })
        #expect(failure("A", in: h.chat) == ChatMessage.Failure(.handoff, code: "offline"))
        #expect(h.coordinator.streamingState.phase == .idle)
        #expect(h.streamer.kickoffs.isEmpty)
    }

    @Test func retryDuringActiveTurnFormsNextTurn() async throws {
        let c = seeded("C", .failed, at: 0, failure: .init(.handoff, code: "offline"), responseId: "C")
        let h = makeTurnHarness(seed: [c, seeded("A", .queued, at: 10)])
        h.streamer.kickoffScripts = [.hang([.claimed]), .reply(["second"])]

        await h.coordinator.reconcile()
        #expect(await eventually { status("A", in: h.chat) == .submitted })

        h.coordinator.retry(messageId: "C")
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.streamer.kickoffs.count == 1)

        h.streamer.releaseHang(with: [.bubble(id: "b1", text: "first"), .done(responseId: "A")])

        #expect(await eventually { h.streamer.kickoffs.count == 2 })
        #expect(h.streamer.kickoffs.last?.turnId == "C")
        #expect(await eventually { status("C", in: h.chat) == .sent })
        #expect(status("A", in: h.chat) == .sent)
        let history = try #require(h.streamer.kickoffs.last?.history.map(\.id))
        #expect(history.last == "C")
        #expect(history.contains("b1"))
        let movedC = try #require(h.chat.messages.first { $0.id == "C" })
        let b1 = try #require(h.chat.messages.first { $0.id == "b1" })
        #expect(movedC.createdAt > b1.createdAt)
    }

    @Test func sendDuringStreamingReplyFollowsItsLaterBubbles() async throws {
        let h = makeTurnHarness()
        h.streamer.kickoffScripts = [.hang([.claimed, .bubble(id: "b1", text: "first")]), .reply(["second"])]
        let a = ChatMessage.userDraft(text: "A")
        h.coordinator.send(a)
        #expect(await eventually { status(a.id, in: h.chat) == .sent })

        let b = ChatMessage.userDraft(text: "B")
        h.coordinator.send(b)
        #expect(await eventually { status(b.id, in: h.chat) == .queued })
        h.streamer.releaseHang(with: [.bubble(id: "b2", text: "more"), .done(responseId: a.id)])

        #expect(await eventually { h.streamer.kickoffs.count == 2 })
        let history = try #require(h.streamer.kickoffs.last?.history.map(\.id))
        #expect(history.last == b.id)
        #expect(history.contains("b1"))
        #expect(history.contains("b2"))
    }

    // MARK: - Lifecycle

    @Test func flushForBackgroundSubmitsImmediately() async {
        var timing = ChatTurnTiming.immediate
        timing.preReplyDelay = 100...100
        let h = makeTurnHarness(timing: timing)
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)
        await h.coordinator.flushForBackground()

        #expect(h.streamer.kickoffs.count == 1)
        let handedOff: Set<ChatMessage.Status> = [.submitted, .sent]
        #expect(status(a.id, in: h.chat).map(handedOff.contains) == true)
    }

    @Test func flushWaitsPastActiveTurnAndSubmitsTheNext() async {
        var timing = ChatTurnTiming.immediate
        timing.preReplyDelay = 100...100
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed]), .reply(["second"])]
        let a = ChatMessage.userDraft(text: "A")
        h.coordinator.send(a)
        await h.coordinator.flushForBackground()
        #expect(status(a.id, in: h.chat) == .submitted)

        let b = ChatMessage.userDraft(text: "B")
        h.coordinator.send(b)
        #expect(await eventually { status(b.id, in: h.chat) == .queued })

        let flush = Task { await h.coordinator.flushForBackground() }
        // Lets the flush reach its wait loop before the active turn settles.
        try? await Task.sleep(for: .milliseconds(100))
        h.streamer.releaseHang(with: [.bubble(id: "b1", text: "first"), .done(responseId: a.id)])
        await flush.value

        #expect(h.streamer.kickoffs.count == 2)
        #expect(h.streamer.kickoffs.last?.turnId == b.id)
        let handedOff: Set<ChatMessage.Status> = [.submitted, .sent]
        #expect(status(b.id, in: h.chat).map(handedOff.contains) == true)
    }

    @Test func cancelledFlushLeavesTheNextTurnToTheDebounce() async {
        var timing = ChatTurnTiming.immediate
        timing.preReplyDelay = 100...100
        let h = makeTurnHarness(timing: timing)
        h.streamer.kickoffScripts = [.hang([.claimed]), .reply(["second"])]
        let a = ChatMessage.userDraft(text: "A")
        h.coordinator.send(a)
        await h.coordinator.flushForBackground()
        #expect(status(a.id, in: h.chat) == .submitted)

        let b = ChatMessage.userDraft(text: "B")
        h.coordinator.send(b)
        #expect(await eventually { status(b.id, in: h.chat) == .queued })

        let flush = Task { await h.coordinator.flushForBackground() }
        try? await Task.sleep(for: .milliseconds(100))
        flush.cancel()
        await flush.value
        h.streamer.releaseHang(with: [.bubble(id: "b1", text: "first"), .done(responseId: a.id)])
        try? await Task.sleep(for: .milliseconds(200))

        #expect(h.streamer.kickoffs.count == 1)
        #expect(status(b.id, in: h.chat) == .queued)
        h.coordinator.cancelAll()
    }

    @Test func cancelAllThenReconcileResumesCheckingQueuedAndSubmitted() async {
        let h = makeTurnHarness(seed: [
            seeded("S", .submitted, at: 0, responseId: "S"),
            seeded("C", .checking, at: 10),
            seeded("Q", .queued, at: 20),
        ])
        h.streamer.states["S"] = .live
        h.streamer.attachScripts = [.hang([]), .reply(["hi"])]
        h.moderation.delay = 5
        await h.coordinator.reconcile()
        #expect(await eventually { h.streamer.attaches == ["S"] && h.moderation.checkCount == 1 })

        h.coordinator.cancelAll()
        #expect(status("C", in: h.chat) == .checking)
        #expect(status("S", in: h.chat) == .submitted)

        // Lets the re-attach start before C clears moderation, as it does
        // against a real server.
        h.moderation.delay = 0.2
        await h.coordinator.reconcile()

        #expect(await eventually { status("C", in: h.chat) == .sent && status("Q", in: h.chat) == .sent })
        #expect(status("S", in: h.chat) == .sent)
        #expect(h.streamer.attaches == ["S", "S"])
        #expect(h.streamer.kickoffs.count == 1)
        #expect(h.streamer.kickoffs.first?.turnId == "Q")
        #expect(h.moderation.checkCount == 2)
    }

    @Test func consentWithdrawalFailsPendingAndNothingAutoSends() async {
        let h = makeTurnHarness()
        let a = ChatMessage.userDraft(text: "A")

        h.coordinator.send(a)
        h.coordinator.consentChanged(granted: false)

        #expect(failure(a.id, in: h.chat) == ChatMessage.Failure(.handoff, code: "consent"))

        h.coordinator.consentChanged(granted: true)
        await h.coordinator.reconcile()
        try? await Task.sleep(for: .milliseconds(200))
        #expect(h.streamer.kickoffs.isEmpty)
        #expect(status(a.id, in: h.chat) == .failed)
    }

    @Test func cancelAllAfterWipeSendsNothing() async {
        let debouncing = makeTurnHarness()
        debouncing.coordinator.send(.userDraft(text: "A"))
        debouncing.chat.deleteAllLocalMessages()
        debouncing.coordinator.cancelAll()
        try? await Task.sleep(for: .milliseconds(300))
        #expect(debouncing.streamer.kickoffs.isEmpty)
        #expect(debouncing.chat.messages.isEmpty)

        let streaming = makeTurnHarness()
        streaming.streamer.kickoffScripts = [.hang([.claimed])]
        let b = ChatMessage.userDraft(text: "B")
        streaming.coordinator.send(b)
        #expect(await eventually { status(b.id, in: streaming.chat) == .submitted })

        streaming.chat.deleteAllLocalMessages()
        streaming.coordinator.cancelAll()
        streaming.streamer.releaseHang(with: [.bubble(id: "late", text: "x"), .done(responseId: b.id)])
        try? await Task.sleep(for: .milliseconds(300))
        #expect(streaming.chat.messages.isEmpty)
        #expect(streaming.streamer.deletes.isEmpty)
        #expect(streaming.coordinator.streamingState.phase == .idle)
    }
}
