import Foundation
import OSLog

/// Tunable timing for chat playback. Tweak constants to change how the
/// persona "feels".
enum ChatPlayback {
    /// During this pause, `streamingState` stays idle so a follow-up send can
    /// cancel the pending reply and restart the timer — the user can chain
    /// messages without the persona jumping in mid-thought.
    static let preReplyDelay: ClosedRange<Double> = 3.5...5.0

    /// Polled wait that holds the reply until the composer has been empty
    /// *and* untouched for `composerQuietPeriod` seconds. The quiet
    /// requirement is what catches the "send, then immediately pick the
    /// keyboard back up" case the empty check alone misses. Capped so the
    /// persona can't be blocked forever.
    static let composerIdleDelay: Double = 0.4
    static let composerQuietPeriod: Double = 2.5
    static let maxComposerWait: Double = 30.0

    static let typingBaseSeconds: Double = 1.2
    static let typingPerCharacterSeconds: Double = 0.10
    static let typingJitterRange: ClosedRange<Double> = 0.9...1.25
    static let typingMinSeconds: Double = 1.6
    static let typingMaxSeconds: Double = 8.0

    /// Lets the "sending photo" indicator register even when the image
    /// returns instantly from cache.
    static let photoSettleSeconds: Double = 0.6
}

@Observable
@MainActor
final class ChatViewModel {
    private(set) var streamingState = ChatStreamingState()
    var composerText: String = "" {
        didSet { lastComposerActivityAt = Date() }
    }
    /// Mirrors `ChatView`'s camera sheet. Holds the persona's reply while
    /// open and bypasses `maxComposerWait` — an open camera is active
    /// attention, not a forgotten draft.
    var isComposingPhoto: Bool = false {
        didSet { lastComposerActivityAt = Date() }
    }
    var moderationAlert: ModerationAlert?

    @ObservationIgnored
    private var lastComposerActivityAt: Date = Date()

    struct ModerationAlert: Identifiable, Equatable {
        let id = UUID()
        let messageId: String
        let originalText: String
        let categories: [String]

        var displayMessage: String {
            "This message can't be sent because it appears to violate our content policy."
                + (categories.isEmpty ? "" : " (\(categories.joined(separator: ", ")))")
                + " Please edit it and try again."
        }
    }

    /// Pills for the most recent turn that produced saved memories. Attached
    /// to the last assistant bubble's id so `ChatView` can render "✦ Memory
    /// saved" below it. Transient — not persisted, cleared on the next turn
    /// or on app relaunch by design.
    private(set) var lastTurnPills: TurnPills?

    #if DEBUG
    /// DEBUG-only twin of `lastTurnPills` for inserted persona self-facts.
    /// Self-facts are deliberately silent in production (see
    /// `PersonaSelfFactRepository` docs); this surface exists only so an
    /// engineer can see what the persona just committed about itself in
    /// real time. Never rendered in release builds.
    private(set) var lastTurnSelfFactPills: TurnPills?
    #endif

    struct TurnPills: Equatable {
        let messageId: String
        let texts: [String]
    }

    private let chat: ChatRepository
    private let persona: PersonaRepository
    private let auth: AuthService
    private let memories: MemoryRepository
    private let personaSelfFacts: PersonaSelfFactRepository
    private let moderation: ModerationService
    private let quotaLedger: ChatQuotaLedger

    private var currentTask: Task<Void, Never>?

    init(
        chat: ChatRepository,
        persona: PersonaRepository,
        auth: AuthService,
        memories: MemoryRepository,
        personaSelfFacts: PersonaSelfFactRepository,
        moderation: ModerationService,
        quotaLedger: ChatQuotaLedger? = nil
    ) {
        self.chat = chat
        self.persona = persona
        self.auth = auth
        self.memories = memories
        self.personaSelfFacts = personaSelfFacts
        self.moderation = moderation
        self.quotaLedger = quotaLedger ?? UserDefaultsChatQuotaLedger()
    }

    var messages: [ChatMessage] { chat.messages }
    var hasLoaded: Bool { chat.hasLoaded }

    var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !streamingState.isStreamInFlight
    }

    static let freeMessageQuota = 20

    var userMessageCount: Int {
        quotaLedger.carriedUserMessageCount
            + chat.messages.lazy.filter { $0.role == .user }.count
    }

    var isOverFreeQuota: Bool {
        userMessageCount >= Self.freeMessageQuota
    }

    var showPaywall: Bool = false

    private var hasPendingComposerDraft: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || isComposingPhoto
    }

    func bootstrap() async {
        guard let uid = auth.currentUid else { return }
        if !chat.hasLoaded {
            await chat.bootstrap(uid: uid)
        }
    }

    func send() {
        guard AIConsentStore.shared.isGranted else { return }
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !streamingState.isStreamInFlight else { return }
        guard let uid = auth.currentUid else { return }

        composerText = ""
        HapticFeedback.tap()
        dispatch(userMessage: .userDraft(text: trimmed), uid: uid, errorLabel: "Send")
    }

    func sendPhoto(jpegData: Data, mimeType: String) {
        guard AIConsentStore.shared.isGranted else { return }
        guard !streamingState.isStreamInFlight else { return }
        guard let uid = auth.currentUid else { return }

        HapticFeedback.tap()
        let draft = ChatMessage.userPhotoDraft(jpegData: jpegData, mimeType: mimeType)
        dispatch(userMessage: draft, uid: uid, errorLabel: "Send photo")
    }

    private func dispatch(userMessage: ChatMessage, uid: String, errorLabel: String) {
        chat.append(userMessage)
        currentTask?.cancel()
        currentTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if userMessage.imageData == nil, !userMessage.text.isEmpty {
                    do {
                        try await self.moderation.check(userMessage.text)
                    } catch let ModerationError.flagged(categories) {
                        HapticFeedback.error()
                        self.chat.updateStatus(id: userMessage.id, status: .failed)
                        self.moderationAlert = ModerationAlert(
                            messageId: userMessage.id,
                            originalText: userMessage.text,
                            categories: categories
                        )
                        Log.chat.notice("Moderation flagged \(errorLabel, privacy: .public): \(categories.joined(separator: ","), privacy: .public)")
                        return
                    }
                    // Network/transient errors fall through — fail open so the
                    // user isn't blocked from sending by a flaky moderation
                    // round-trip; the chat callable retries server-side.
                }
                try await self.chat.sendUserMessage(userMessage, uid: uid)
                self.chat.updateStatus(id: userMessage.id, status: .sent)

                let pause = Double.random(in: ChatPlayback.preReplyDelay)
                try? await Task.sleep(for: .seconds(pause))
                if Task.isCancelled { return }

                // Hold the reply while the user is mid-thought — keeps the
                // persona from cutting in if they're still typing a follow-up
                // or framing a photo in the camera. The cap is a backstop
                // against forgotten text drafts; an open camera is deliberate
                // attention, so it never trips the cap.
                let waitStart = Date()
                while !Task.isCancelled {
                    let now = Date()
                    let quietFor = now.timeIntervalSince(self.lastComposerActivityAt)
                    let waitedFor = now.timeIntervalSince(waitStart)
                    let userIdle = !self.hasPendingComposerDraft
                        && quietFor >= ChatPlayback.composerQuietPeriod
                    let capReached = waitedFor >= ChatPlayback.maxComposerWait
                        && !self.isComposingPhoto
                    if userIdle || capReached { break }
                    try? await Task.sleep(for: .seconds(ChatPlayback.composerIdleDelay))
                }
                if Task.isCancelled { return }

                await self.consumeAssistantStream(userMessageId: userMessage.id)
            } catch {
                self.chat.updateStatus(id: userMessage.id, status: .failed)
                guard !Task.isCancelled else { return }
                HapticFeedback.error()
                self.streamingState.phase = .error(message: error.localizedDescription)
                Log.chat.error("\(errorLabel, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func cancelForConsentWithdrawal() {
        currentTask?.cancel()
        currentTask = nil
        // Don't leave a stale error bubble visible after the user grants
        // permission again through the composer action.
        streamingState = ChatReducer.reset()
    }

    /// Acknowledge a moderation flag from the alert's OK button: drop the
    /// failed bubble and put the rejected text back in the composer so the
    /// user can edit and resend. If the user has already started typing a
    /// follow-up, prepend the rejected text so nothing they typed gets
    /// clobbered.
    func acknowledgeModerationAlert() {
        guard let alert = moderationAlert else { return }
        chat.delete(id: alert.messageId)
        if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerText = alert.originalText
        } else {
            composerText = alert.originalText + "\n\n" + composerText
        }
        moderationAlert = nil
    }

    func cancelStream() {
        currentTask?.cancel()
        currentTask = nil
        streamingState = .init()
    }

    /// Drains the assistant stream onto the chat store. `.bubble` events
    /// arrive already paced (the server writes them to the response doc at
    /// realistic intervals). Photo intents flip to `.sendingPhoto` so the
    /// user doesn't stare at dead air while Replicate generates.
    private func consumeAssistantStream(userMessageId: String) async {
        streamingState = ChatStreamingState(phase: .thinking)

        var savedMemoryTexts: [String] = []
        #if DEBUG
        var savedSelfFactTexts: [String] = []
        #endif
        var lastBubbleId: String?
        var responseId: String?

        let stream = chat.streamAssistantReply(
            userMessageId: userMessageId,
            persona: persona.persona
        )

        do {
            for try await event in stream {
                if Task.isCancelled { return }
                switch event {
                case .status(.thinking):
                    streamingState.phase = .thinking

                case .bubble(let id, let text):
                    if Task.isCancelled { return }
                    chat.append(
                        ChatMessage(
                            id: id,
                            role: .assistant,
                            text: text,
                            createdAt: Date(),
                            clientCreatedAt: Date(),
                            status: .sent,
                            meta: nil
                        )
                    )
                    lastBubbleId = id
                    HapticFeedback.tap()

                case .photoIntent:
                    streamingState.phase = .sendingPhoto

                case .photo(let id, let base64, let mimeType, let scene, let framing):
                    guard let data = Data(base64Encoded: base64) else {
                        streamingState.phase = .thinking
                        break
                    }
                    try? await Task.sleep(for: .seconds(ChatPlayback.photoSettleSeconds))
                    if Task.isCancelled { return }
                    chat.append(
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
                        )
                    )
                    lastBubbleId = id
                    streamingState.phase = .thinking
                    HapticFeedback.tap()

                case .photoFailed:
                    HapticFeedback.warning()
                    streamingState.phase = .thinking

                case .userFactCandidate(let text, let importance):
                    let result = memories.addAutoCandidate(
                        text: text,
                        importance: importance,
                        personaId: persona.persona?.id ?? Persona.defaultId
                    )
                    if case .inserted(let memory) = result {
                        savedMemoryTexts.append(memory.text)
                    }

                case .selfFactCandidate(let text, let kind, let importance):
                    // Deliberately silent — see PersonaSelfFactRepository docs.
                    let selfFactResult = personaSelfFacts.add(
                        text: text,
                        kind: kind,
                        importance: importance,
                        personaId: persona.persona?.id ?? Persona.defaultId,
                        turnId: userMessageId
                    )
                    #if DEBUG
                    if case .inserted(let fact) = selfFactResult {
                        savedSelfFactTexts.append("\(fact.kind.rawValue): \(fact.text)")
                    }
                    #else
                    _ = selfFactResult
                    #endif

                case .done(let rid):
                    responseId = rid

                case .error(_, let message):
                    HapticFeedback.error()
                    streamingState.phase = .error(message: message)
                    Log.chat.error("Stream error: \(message, privacy: .public)")
                    return
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            HapticFeedback.error()
            streamingState.phase = .error(message: error.localizedDescription)
            Log.chat.error("Stream threw: \(error.localizedDescription, privacy: .public)")
            return
        }

        streamingState.responseId = responseId

        if !savedMemoryTexts.isEmpty, let id = lastBubbleId {
            lastTurnPills = TurnPills(messageId: id, texts: savedMemoryTexts)
        }

        #if DEBUG
        if !savedSelfFactTexts.isEmpty, let id = lastBubbleId {
            lastTurnSelfFactPills = TurnPills(messageId: id, texts: savedSelfFactTexts)
        }
        #endif

        streamingState = .init()
    }

    #if DEBUG
    /// Preview hook — seeds the otherwise `private(set)` streaming state so
    /// previews can render activity rows and saved-memory disclosures without
    /// going through `dispatch(...)` and a real backend.
    func setForPreview(streamingPhase: ChatStreamingState.Phase, savedMemoryTexts: [String] = []) {
        streamingState = ChatStreamingState(phase: streamingPhase)
        if !savedMemoryTexts.isEmpty, let messageId = messages.last(where: { $0.role == .assistant })?.id {
            lastTurnPills = TurnPills(messageId: messageId, texts: savedMemoryTexts)
        } else {
            lastTurnPills = nil
        }
    }
    #endif
}
