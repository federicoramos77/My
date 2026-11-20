import Foundation

/// Composer state for `ChatView`. Turn delivery — moderation, debounce,
/// kickoff, retries — belongs to `ChatTurnCoordinator`; this view model
/// only feeds it drafts and reports composer activity back to it.
@Observable
@MainActor
final class ChatViewModel: ComposerActivity {
    var composerText: String = "" {
        didSet { lastComposerActivityAt = Date() }
    }
    /// Mirrors `ChatView`'s camera sheet; an open camera holds the reply.
    var isComposingPhoto: Bool = false {
        didSet { lastComposerActivityAt = Date() }
    }
    var showPaywall: Bool = false

    @ObservationIgnored private(set) var lastComposerActivityAt: Date = Date()

    private let chat: ChatRepository
    private let persona: PersonaRepository
    private let auth: AuthService
    private let turns: ChatTurnCoordinator
    private let quotaLedger: ChatQuotaLedger

    init(
        chat: ChatRepository,
        persona: PersonaRepository,
        auth: AuthService,
        turns: ChatTurnCoordinator,
        quotaLedger: ChatQuotaLedger? = nil
    ) {
        self.chat = chat
        self.persona = persona
        self.auth = auth
        self.turns = turns
        self.quotaLedger = quotaLedger ?? UserDefaultsChatQuotaLedger()
        // SwiftUI re-runs `ChatView.init` on parent updates and discards the
        // extra view models; a discarded one must not take the weak slot.
        if turns.composer == nil {
            turns.composer = self
        }
    }

    var messages: [ChatMessage] { chat.messages }
    var hasLoaded: Bool { chat.hasLoaded }
    var streamingState: ChatStreamingState { turns.streamingState }
    var lastTurnPills: TurnPills? { turns.lastTurnPills }
    #if DEBUG
    var lastTurnSelfFactPills: TurnPills? { turns.lastTurnSelfFactPills }
    #endif

    var moderationAlert: ModerationAlert? {
        get { turns.moderationAlert }
        set { turns.moderationAlert = newValue }
    }

    var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !streamingState.isStreamInFlight
    }

    var hasPendingComposerDraft: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || isComposingPhoto
    }

    static let freeMessageQuota = 20

    var userMessageCount: Int {
        quotaLedger.carriedUserMessageCount
            + chat.messages.lazy.filter { $0.role == .user }.count
    }

    var isOverFreeQuota: Bool {
        userMessageCount >= Self.freeMessageQuota
    }

    /// Only the newest handoff failure names its reason; reply failures get
    /// their own row (`replyFailureRow`) instead of a caption.
    func deliveryCaption(for message: ChatMessage) -> String? {
        guard message.role == .user, message.status == .failed else { return nil }
        let failure = message.failure ?? ChatMessage.Failure(.moderationUnavailable)
        guard failure.category != .reply, failure.category != .flagged else { return nil }
        let newestHandoff = chat.messages.last {
            $0.role == .user && $0.status == .failed && $0.failure?.category == .handoff
        }
        return ChatFailureCopy.caption(
            for: failure,
            showsReason: newestHandoff?.id == message.id,
            personaName: personaName
        )
    }

    /// The daily cap can't be retried away: the next day's send revives the
    /// failed tail instead.
    var replyFailureRow: (afterMessageId: String, text: String, canRetry: Bool)? {
        guard let replyFailure = turns.replyFailure else { return nil }
        return (
            replyFailure.afterMessageId,
            ChatFailureCopy.replyRow(for: replyFailure.failure, personaName: personaName),
            replyFailure.failure.code != "daily_message_limit"
        )
    }

    /// Runs from the mounted view's `.task`, so it reclaims the slot when an
    /// outgoing `ChatView`'s view model outlived this one's init.
    func bootstrap() async {
        turns.composer = self
        guard let uid = auth.currentUid, !chat.hasLoaded else { return }
        await chat.bootstrap(uid: uid)
    }

    func send() {
        guard AIConsentStore.shared.isGranted else { return }
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !streamingState.isStreamInFlight else { return }
        guard auth.currentUid != nil else { return }

        composerText = ""
        HapticFeedback.tap()
        turns.send(.userDraft(text: trimmed))
    }

    func sendPhoto(jpegData: Data, mimeType: String) {
        guard AIConsentStore.shared.isGranted else { return }
        guard !streamingState.isStreamInFlight else { return }
        guard auth.currentUid != nil else { return }

        HapticFeedback.tap()
        turns.send(.userPhotoDraft(jpegData: jpegData, mimeType: mimeType))
    }

    func retry(messageId: String) {
        turns.retry(messageId: messageId)
    }

    func retryReply() {
        turns.retryReply()
    }

    /// The flagged bubble is dropped and its text returns to the composer,
    /// ahead of anything the user has typed since.
    func acknowledgeModerationAlert() {
        guard let originalText = turns.acknowledgeModerationAlert() else { return }
        if composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            composerText = originalText
        } else {
            composerText = originalText + "\n\n" + composerText
        }
    }

    private var personaName: String { persona.persona?.displayName ?? "" }

    #if DEBUG
    func setForPreview(streamingPhase: ChatStreamingState.Phase, savedMemoryTexts: [String] = []) {
        turns.setForPreview(streamingPhase: streamingPhase, savedMemoryTexts: savedMemoryTexts)
    }
    #endif
}
