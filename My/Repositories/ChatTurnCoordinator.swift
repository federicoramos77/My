import Foundation
import OSLog

@MainActor
protocol ComposerActivity: AnyObject {
    var lastComposerActivityAt: Date { get }
    var hasPendingComposerDraft: Bool { get }
    var isComposingPhoto: Bool { get }
}

/// Carries a chat turn from send to settled reply: per-message moderation,
/// the pre-reply debounce, kickoff with retries, reattach after listener
/// errors and the stall guard. Every step lands in the messages' delivery
/// state, so `reconcile()` can resume from SwiftData alone after a relaunch.
/// At most one turn streams at a time; anything queued meanwhile forms the
/// next turn once it settles.
@Observable
@MainActor
final class ChatTurnCoordinator {
    private(set) var streamingState = ChatStreamingState()
    /// Memories saved by the latest turn, pinned to its last bubble.
    private(set) var lastTurnPills: TurnPills?
    #if DEBUG
    /// Self-facts are silent in production (see `PersonaSelfFactRepository`);
    /// this lets an engineer see what the persona just committed to.
    private(set) var lastTurnSelfFactPills: TurnPills?
    #endif
    var moderationAlert: ModerationAlert?
    @ObservationIgnored weak var composer: ComposerActivity?

    var replyFailure: (afterMessageId: String, failure: ChatMessage.Failure)? {
        guard let last = replyFailureTurn().last, let failure = last.failure else { return nil }
        return (last.id, failure)
    }

    private let chat: ChatRepository
    private let persona: PersonaRepository
    private let memories: MemoryRepository
    private let personaSelfFacts: PersonaSelfFactRepository
    private let timing: ChatTurnTiming
    private let isConsentGranted: @MainActor () -> Bool
    private let moderationRunner: ChatModerationRunner
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var turnTask: Task<Void, Never>?
    @ObservationIgnored private var isReconciling = false
    @ObservationIgnored private var isLaunchRecovered = false
    @ObservationIgnored private var epoch = 0

    private static let handoffPoll: Duration = .milliseconds(50)
    /// An unreadable doc counts as answerable, so an offline device would
    /// otherwise re-attach forever.
    private static let maxStallRechecks = 2

    init(
        chat: ChatRepository,
        persona: PersonaRepository,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository,
        moderation: ModerationChecking,
        timing: ChatTurnTiming = .live,
        isConsentGranted: @escaping @MainActor () -> Bool = { AIConsentStore.shared.isGranted }
    ) {
        self.chat = chat
        self.persona = persona
        self.memories = memories
        self.personaSelfFacts = personaSelfFacts
        self.timing = timing
        self.isConsentGranted = isConsentGranted
        moderationRunner = ChatModerationRunner(
            chat: chat,
            moderation: moderation,
            retryDelays: timing.moderationRetryDelays
        )
        moderationRunner.onQueued = { [weak self] in self?.ensureDebounce() }
        moderationRunner.onFlagged = { [weak self] in self?.moderationAlert = $0 }
    }

    // MARK: - Commands

    func send(_ draft: ChatMessage) {
        guard isConsentGranted() else { return }
        var message = draft
        message.status = needsModeration(message) ? .checking : .queued
        message.failure = nil
        chat.append(message)
        ChatTurn.revivable(in: chat.messages).forEach(requeue)
        if message.status == .checking {
            moderationRunner.moderate(message.id)
        }
        restartDebounce()
    }

    func retry(messageId: String) {
        guard isConsentGranted(),
              let message = self.message(messageId),
              message.role == .user,
              message.status == .failed,
              message.failure?.category != .flagged
        else { return }
        if !ChatTurn.isInUnansweredTail(messageId, in: chat.messages) {
            chat.moveToBottom(id: messageId)
        }
        requeue(message)
        restartDebounce()
    }

    func retryReply() {
        let ids = replyFailureTurn().map(\.id)
        guard isConsentGranted(), !ids.isEmpty else { return }
        chat.setDelivery(ids: ids, status: .queued)
        debounceTask?.cancel()
        debounceTask = nil
        submitPending()
    }

    func acknowledgeModerationAlert() -> String? {
        guard let alert = moderationAlert else { return nil }
        chat.delete(id: alert.messageId)
        moderationAlert = nil
        return alert.originalText
    }

    /// Launch recovery delivers what a dead session left in reply docs; a
    /// reconcile before it would attach to those same docs and race it.
    func markLaunchRecovered() {
        isLaunchRecovered = true
    }

    func reconcile() async {
        guard isLaunchRecovered, isConsentGranted(), chat.hasLoaded, turnTask == nil, !isReconciling else { return }
        isReconciling = true
        defer { isReconciling = false }
        let startEpoch = epoch

        for message in chat.messages where message.role == .user && message.status == .checking {
            moderationRunner.moderate(message.id)
        }
        for (turnId, ids) in submittedTurns() {
            let docState: ReplyDocState?
            do {
                docState = try await chat.replyState(turnId: turnId)
            } catch {
                // Attaching blind keeps the turn holding newer ones back;
                // the listener or the stall guard settles it.
                Log.chat.notice("chat turn=\(turnId, privacy: .public) reconcile attaching unchecked code=\(ChatErrorClassifier.classify(error).code, privacy: .public)")
                docState = nil
            }
            guard startEpoch == epoch, turnTask == nil else { return }
            switch docState {
            case .live, .done, nil:
                startTurn { await $0.follow(TurnProgress(turnId: turnId, messageIds: ids, claimed: true), kickoff: nil) }
                return
            case .missing, .errored, .reclaimable:
                fail(ids, turnId: turnId, ChatMessage.Failure(.reply, code: "lost"))
            }
        }
        if ChatTurn.pending(in: chat.messages) != nil {
            restartDebounce()
        }
    }

    func flushForBackground() async {
        guard isConsentGranted() else { return }
        await moderationRunner.awaitAll()
        while !Task.isCancelled, chat.messages.contains(where: { $0.role == .user && $0.status == .queued }) {
            if turnTask == nil {
                debounceTask?.cancel()
                debounceTask = nil
                submitPending()
                guard turnTask != nil else { return }
            }
            try? await Task.sleep(for: Self.handoffPoll)
        }
    }

    func consentChanged(granted: Bool) {
        guard !granted else { return }
        cancelAll()
        let pending = chat.messages.filter { $0.role == .user && ($0.status == .checking || $0.status == .queued) }
        chat.setDelivery(
            ids: pending.map(\.id),
            status: .failed,
            failure: ChatMessage.Failure(.handoff, code: "consent")
        )
    }

    func cancelAll() {
        epoch += 1
        moderationRunner.cancelAll()
        debounceTask?.cancel()
        debounceTask = nil
        turnTask?.cancel()
        turnTask = nil
        streamingState = ChatStreamingState()
    }

    #if DEBUG
    func setForPreview(streamingPhase: ChatStreamingState.Phase, savedMemoryTexts: [String] = []) {
        streamingState = ChatStreamingState(phase: streamingPhase)
        if !savedMemoryTexts.isEmpty, let messageId = chat.messages.last(where: { $0.role == .assistant })?.id {
            lastTurnPills = TurnPills(messageId: messageId, texts: savedMemoryTexts)
        } else {
            lastTurnPills = nil
        }
    }
    #endif

    // MARK: - Debounce

    private func restartDebounce() {
        debounceTask?.cancel()
        debounceTask = nil
        guard turnTask == nil else { return }
        debounceTask = Task { [weak self] in
            await self?.debounce()
        }
    }

    private func ensureDebounce() {
        guard debounceTask == nil else { return }
        restartDebounce()
    }

    private func debounce() async {
        try? await Task.sleep(for: .seconds(Double.random(in: timing.preReplyDelay)))
        let waitStart = Date()
        while !Task.isCancelled, !isReadyToSubmit(waitingSince: waitStart) {
            try? await Task.sleep(for: .seconds(timing.composerPoll))
        }
        guard !Task.isCancelled else { return }
        debounceTask = nil
        submitPending()
    }

    private func isReadyToSubmit(waitingSince waitStart: Date) -> Bool {
        guard !chat.messages.contains(where: { $0.role == .user && $0.status == .checking }) else { return false }
        guard let composer else { return true }
        let now = Date()
        let isQuiet = now.timeIntervalSince(composer.lastComposerActivityAt) >= timing.composerQuietPeriod
        let isIdle = isQuiet && !composer.hasPendingComposerDraft && !composer.isComposingPhoto
        let capReached = !composer.isComposingPhoto && now.timeIntervalSince(waitStart) >= timing.maxComposerWait
        return isIdle || capReached
    }

    // MARK: - Turn

    private func submitPending() {
        guard isConsentGranted(), turnTask == nil, let turn = ChatTurn.pending(in: chat.messages) else { return }
        startTurn { await $0.run(turn) }
    }

    private func startTurn(_ body: @escaping @MainActor (ChatTurnCoordinator) async -> Void) {
        turnTask = Task { [weak self] in
            guard let self else { return }
            await body(self)
            guard !Task.isCancelled else { return }
            turnTask = nil
            streamingState = ChatStreamingState()
            if ChatTurn.pending(in: chat.messages) != nil {
                restartDebounce()
            }
        }
    }

    /// Messages that already carry a turn ID may have reached the server
    /// before a failure or a kill: attach to a reply that is still there
    /// rather than asking twice.
    private func run(_ turn: ChatTurn) async {
        for prior in priorTurnIds(of: turn) {
            let docState: ReplyDocState
            do {
                docState = try await chat.replyState(turnId: prior)
                guard !Task.isCancelled else { return }
                if docState == .errored {
                    try await chat.clearReply(turnId: prior)
                }
            } catch {
                guard !Task.isCancelled else { return }
                failHandoff(turn.messageIds, turnId: turn.id, code: ChatErrorClassifier.classify(error).code)
                return
            }
            guard !Task.isCancelled else { return }
            if docState == .live || docState == .done {
                let ids = turn.messageIds.filter { message($0)?.meta?.responseId == prior }
                markSubmitted(ids)
                await follow(TurnProgress(turnId: prior, messageIds: ids, claimed: true), kickoff: nil)
                return
            }
        }
        let ids = turn.messageIds.filter { message($0) != nil }
        guard !ids.isEmpty else { return }
        moveBelowNewerReplies(ids)
        chat.setDelivery(ids: ids, status: .queued, responseId: turn.id)
        await follow(TurnProgress(turnId: turn.id, messageIds: ids, claimed: false), kickoff: turn)
    }

    private func follow(_ progress: TurnProgress, kickoff turn: ChatTurn?) async {
        var kickoffDelays = timing.kickoffRetryDelays[...]
        var listenerDelays = timing.listenerRetryDelays[...]
        var stallRechecks = Self.maxStallRechecks
        streamingState = ChatStreamingState(phase: .thinking)
        while true {
            let stream: AsyncThrowingStream<StreamEvent, Error>
            if let turn, !progress.claimed {
                stream = chat.streamReply(for: turn, persona: persona.persona)
            } else {
                stream = chat.attachReply(turnId: progress.turnId)
            }
            switch await consume(stream, into: progress) {
            case .settled, .cancelled:
                return
            case .stalled:
                let docState = stallRechecks > 0 ? await answerableState(progress) : nil
                guard !Task.isCancelled else { return }
                guard let docState else {
                    settleUnanswered(progress, code: "stall")
                    return
                }
                // A finished reply a fresh attach can't deliver (a photo the
                // server died generating) never will.
                stallRechecks = docState == .done ? 0 : stallRechecks - 1
                Log.chat.notice("chat turn=\(progress.turnId, privacy: .public) stalled with its reply still there, reattaching")
            case .interrupted(let code, let isTransient):
                let delay = progress.claimed
                    ? listenerDelays.popFirst()
                    : (isTransient ? kickoffDelays.popFirst() : nil)
                guard let delay else {
                    if progress.claimed {
                        settleUnanswered(progress, code: "lost")
                    } else {
                        failHandoff(progress.messageIds, turnId: progress.turnId, code: code)
                    }
                    return
                }
                Log.chat.notice("chat turn=\(progress.turnId, privacy: .public) interrupted code=\(code, privacy: .public), retrying")
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
            }
        }
    }

    private func consume(
        _ stream: AsyncThrowingStream<StreamEvent, Error>,
        into progress: TurnProgress
    ) async -> StreamOutcome {
        progress.lastEventAt = Date()
        let stallTimeout = timing.stallTimeout
        return await withTaskGroup(of: StreamOutcome.self) { group in
            group.addTask { @MainActor [weak self] in
                do {
                    for try await event in stream {
                        guard let self, !Task.isCancelled else { return .cancelled }
                        progress.lastEventAt = Date()
                        let isTerminal = await handle(event, progress)
                        if Task.isCancelled { return .cancelled }
                        if isTerminal { return .settled }
                    }
                    return Task.isCancelled ? .cancelled : .interrupted(code: "unknown", isTransient: false)
                } catch {
                    guard !Task.isCancelled else { return .cancelled }
                    let classified = ChatErrorClassifier.classify(error)
                    return .interrupted(code: classified.code, isTransient: classified.isTransient)
                }
            }
            group.addTask { @MainActor in
                while !Task.isCancelled {
                    let quietFor = Date().timeIntervalSince(progress.lastEventAt)
                    if quietFor >= stallTimeout { return .stalled }
                    try? await Task.sleep(for: .seconds(stallTimeout - quietFor))
                }
                return .cancelled
            }
            let outcome = await group.next() ?? .cancelled
            group.cancelAll()
            return outcome
        }
    }

    /// The stall clock keeps running while iOS suspends the app, so a resume
    /// after a long background reads as a stall before Firestore reconnects.
    /// A claimed turn whose doc can't be read yet is given the benefit of
    /// the doubt, as in `reconcile()`. `nil` means the turn is unanswered.
    private func answerableState(_ progress: TurnProgress) async -> ReplyDocState? {
        let docState: ReplyDocState
        do {
            docState = try await chat.replyState(turnId: progress.turnId)
        } catch {
            return progress.claimed ? .live : nil
        }
        guard !Task.isCancelled, docState == .live || docState == .done else { return nil }
        if !progress.claimed {
            progress.claimed = true
            markSubmitted(progress.messageIds)
        }
        return docState
    }

    /// Returns `true` on the turn's terminal event; the stream is dropped
    /// there, so a duplicate `.error` (leftover doc + `ok: false`) is ignored.
    private func handle(_ event: StreamEvent, _ progress: TurnProgress) async -> Bool {
        switch event {
        case .status(.thinking):
            streamingState.phase = .thinking

        case .claimed:
            guard !progress.claimed else { break }
            progress.claimed = true
            markSubmitted(progress.messageIds)

        case .bubble(let id, let text):
            saveReply(
                ChatMessage(
                    id: id,
                    role: .assistant,
                    text: text,
                    createdAt: Date(),
                    clientCreatedAt: Date(),
                    status: .sent,
                    meta: nil
                ),
                progress
            )

        case .photoIntent:
            progress.photoPending = true
            streamingState.phase = .sendingPhoto

        case .photo(let id, let base64, let mimeType, let scene, let framing):
            progress.photoPending = false
            guard let data = Data(base64Encoded: base64) else {
                streamingState.phase = .thinking
                break
            }
            try? await Task.sleep(for: .seconds(ChatPlayback.photoSettleSeconds))
            guard !Task.isCancelled else { return false }
            saveReply(
                ChatMessage(
                    id: id,
                    role: .assistant,
                    text: "",
                    createdAt: Date(),
                    clientCreatedAt: Date(),
                    status: .sent,
                    meta: nil,
                    imageData: data,
                    imageMimeType: mimeType,
                    imageScene: scene,
                    imageFraming: framing
                ),
                progress
            )
            streamingState.phase = .thinking

        case .photoFailed:
            progress.photoPending = false
            HapticFeedback.warning()
            streamingState.phase = .thinking

        case .userFactCandidate(let text, let importance):
            let result = memories.addAutoCandidate(text: text, importance: importance, personaId: personaId)
            if case .inserted(let memory) = result {
                progress.memoryTexts.append(memory.text)
            }

        case .selfFactCandidate(let text, let kind, let importance):
            let result = personaSelfFacts.add(
                text: text,
                kind: kind,
                importance: importance,
                personaId: personaId,
                turnId: progress.turnId
            )
            #if DEBUG
            if case .inserted(let fact) = result {
                progress.selfFactTexts.append("\(fact.kind.rawValue): \(fact.text)")
            }
            #else
            _ = result
            #endif

        case .done:
            complete(progress)
            return true

        case .error(let code, _):
            chat.deleteReply(turnId: progress.turnId)
            if !progress.hasReply, fail(progress.messageIds, turnId: progress.turnId, ChatMessage.Failure(.reply, code: code)) {
                HapticFeedback.error()
            }
            streamingState = ChatStreamingState()
            return true
        }
        return false
    }

    /// Reattach replays bubbles already saved, so rows are only appended once.
    private func saveReply(_ message: ChatMessage, _ progress: TurnProgress) {
        if self.message(message.id) == nil {
            chat.append(message)
            HapticFeedback.tap()
        }
        progress.lastBubbleId = message.id
        guard !progress.hasReply else { return }
        progress.hasReply = true
        progress.claimed = true
        chat.setDelivery(ids: progress.messageIds, status: .sent)
    }

    private func complete(_ progress: TurnProgress) {
        // The doc goes only once its turn is sent, so a settled turn can
        // never be resubmitted.
        if !progress.hasReply {
            chat.setDelivery(ids: progress.messageIds, status: .sent)
        }
        chat.deleteReply(turnId: progress.turnId)
        if !progress.memoryTexts.isEmpty, let id = progress.lastBubbleId {
            lastTurnPills = TurnPills(messageId: id, texts: progress.memoryTexts)
        }
        #if DEBUG
        if !progress.selfFactTexts.isEmpty, let id = progress.lastBubbleId {
            lastTurnSelfFactPills = TurnPills(messageId: id, texts: progress.selfFactTexts)
        }
        #endif
        streamingState = ChatStreamingState()
    }

    /// The doc is kept: the server re-claims it, and launch recovery can
    /// still deliver the rest of a partial reply.
    private func settleUnanswered(_ progress: TurnProgress, code: String) {
        if progress.photoPending {
            progress.photoPending = false
            HapticFeedback.warning()
        }
        if progress.hasReply {
            Log.chat.notice("chat turn=\(progress.turnId, privacy: .public) left partial code=\(code, privacy: .public)")
        } else if fail(progress.messageIds, turnId: progress.turnId, ChatMessage.Failure(.reply, code: code)) {
            HapticFeedback.error()
        }
        streamingState = ChatStreamingState()
    }

    private func failHandoff(_ ids: [String], turnId: String, code: String) {
        if fail(ids, turnId: turnId, ChatMessage.Failure(.handoff, code: code)) {
            HapticFeedback.error()
        }
        streamingState = ChatStreamingState()
    }

    /// Launch recovery can deliver a turn while this coordinator still
    /// follows it; a reply already in the chat is never undone.
    @discardableResult
    private func fail(_ ids: [String], turnId: String, _ failure: ChatMessage.Failure) -> Bool {
        let undelivered = unsent(ids)
        guard !undelivered.isEmpty else { return false }
        chat.setDelivery(ids: undelivered, status: .failed, failure: failure)
        Log.chat.notice("chat turn=\(turnId, privacy: .public) failed \(failure.rawValue, privacy: .public)")
        return true
    }

    private func markSubmitted(_ ids: [String]) {
        chat.setDelivery(ids: unsent(ids), status: .submitted)
    }

    private func unsent(_ ids: [String]) -> [String] {
        ids.filter { message($0)?.status != .sent }
    }

    // MARK: - Message state

    private var personaId: String { persona.persona?.id ?? Persona.defaultId }

    private func message(_ id: String) -> ChatMessage? {
        chat.messages.first { $0.id == id }
    }

    private func needsModeration(_ message: ChatMessage) -> Bool {
        !message.hasImage && !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Handoff and reply failures already passed moderation, except a consent
    /// handoff: that one can land before the check ever ran.
    private func requeue(_ message: ChatMessage) {
        let failure = message.failure
        let passedModeration = failure?.category == .reply
            || (failure?.category == .handoff && failure?.code != "consent")
        let recheck = !passedModeration && needsModeration(message)
        chat.setDelivery(ids: [message.id], status: recheck ? .checking : .queued)
        if recheck {
            moderationRunner.moderate(message.id)
        }
    }

    /// A turn queued while an earlier reply was still arriving sorts above
    /// that reply's later bubbles, which would cut them from its history.
    private func moveBelowNewerReplies(_ ids: [String]) {
        let turnMessages = ids.compactMap { self.message($0) }.sorted { $0.createdAt < $1.createdAt }
        guard let turnStart = turnMessages.first?.createdAt,
              chat.messages.contains(where: { $0.role == .assistant && $0.createdAt > turnStart }),
              let latest = chat.messages.map(\.createdAt).max()
        else { return }
        let step: TimeInterval = 0.001
        let base = max(Date(), latest.addingTimeInterval(step))
        for (offset, message) in turnMessages.enumerated() {
            chat.moveToBottom(id: message.id, now: base.addingTimeInterval(Double(offset) * step))
        }
    }

    private func priorTurnIds(of turn: ChatTurn) -> [String] {
        var seen = Set<String>()
        return turn.messageIds
            .compactMap { message($0)?.meta?.responseId }
            .filter { seen.insert($0).inserted }
    }

    private func submittedTurns() -> [(turnId: String, ids: [String])] {
        var order: [String] = []
        var groups: [String: [String]] = [:]
        for message in chat.messages where message.role == .user && message.status == .submitted {
            let turnId = message.meta?.responseId ?? message.id
            if groups[turnId] == nil { order.append(turnId) }
            groups[turnId, default: []].append(message.id)
        }
        return order.map { ($0, groups[$0] ?? []) }
    }

    private func replyFailureTurn() -> [ChatMessage] {
        let failed = chat.messages.filter {
            $0.role == .user && $0.status == .failed && $0.failure?.category == .reply
        }
        guard let newest = failed.max(by: { $0.createdAt < $1.createdAt }) else { return [] }
        return failed
            .filter { $0.meta?.responseId == newest.meta?.responseId }
            .sorted { $0.createdAt < $1.createdAt }
    }
}

private nonisolated enum StreamOutcome: Sendable {
    case settled
    case cancelled
    case stalled
    case interrupted(code: String, isTransient: Bool)
}

private final class TurnProgress {
    let turnId: String
    let messageIds: [String]
    var claimed: Bool
    var hasReply = false
    var photoPending = false
    var lastEventAt = Date()
    var lastBubbleId: String?
    var memoryTexts: [String] = []
    var selfFactTexts: [String] = []

    init(turnId: String, messageIds: [String], claimed: Bool) {
        self.turnId = turnId
        self.messageIds = messageIds
        self.claimed = claimed
    }
}
