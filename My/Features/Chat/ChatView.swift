import SwiftUI

struct ChatView: View {
    @State private var vm: ChatViewModel
    @State private var showSettings: Bool = false
    @State private var showMemories: Bool = false
    @State private var presentingCamera: Bool = false
    @State private var scrollTask: Task<Void, Never>?
    @State private var isNearBottom: Bool = true
    @State private var scrollPosition: ScrollPosition = .init(edge: .bottom)
    @State private var composerFocused = false

    @Environment(ChatRepository.self) private var chatRepository
    @Environment(ChatTurnCoordinator.self) private var chatTurns
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFacts
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(StoreKitService.self) private var storeKit
    @Environment(PersonaService.self) private var personaService
    @Environment(PendingPersonaJobStore.self) private var pendingJobStore

    @State private var createFlow: CreatePersonaFlow.Mode?
    @State private var consentRequest = AIConsentRequest()

    init(
        chat: ChatRepository,
        persona: PersonaRepository,
        auth: AuthService,
        turns: ChatTurnCoordinator
    ) {
        _vm = State(initialValue: ChatViewModel(
            chat: chat,
            persona: persona,
            auth: auth,
            turns: turns
        ))
    }

    #if DEBUG
    init(previewViewModel: ChatViewModel) {
        _vm = State(initialValue: previewViewModel)
        let previewConsent = AIConsentStore(
            defaults: UserDefaults(suiteName: "chat.preview.\(UUID().uuidString)")!,
            sync: { _ in }
        )
        previewConsent.choose(.granted)
        _consentRequest = State(initialValue: AIConsentRequest(consent: previewConsent))
    }
    #endif

    var body: some View {
        NavigationStack {
            chatContent
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        ChatHeaderView(persona: personaRepo.persona) {
                            showSettings = true
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .appNavigationBarBackground()
                .toolbarColorScheme(.dark, for: .navigationBar)
                .sheet(isPresented: $showSettings) {
                    SettingsSheet(onCreatePersona: { createFlow = .fresh })
                }
                .sheet(isPresented: $showMemories) {
                    NavigationStack {
                        MemoriesListView()
                            .toolbar {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Done") { showMemories = false }
                                        .fontWeight(.semibold)
                                        .foregroundStyle(palette.accent)
                                }
                            }
                    }
                }
                .alert(item: Binding(
                    get: { vm.moderationAlert },
                    set: { newValue in
                        // The alert is dismissed by setting `moderationAlert`
                        // to nil — route that through the VM so we also
                        // delete the bubble and restore the composer text.
                        if newValue == nil { vm.acknowledgeModerationAlert() }
                    }
                )) { alert in
                    Alert(
                        title: Text("Message can't be sent"),
                        message: Text(alert.displayMessage),
                        dismissButton: .default(Text("OK"))
                    )
                }
        }
        .task {
            await vm.bootstrap()
            if createFlow == nil,
               personaRepo.persona != nil,
               let pending = try? pendingJobStore.current(),
               pending.kind == .create {
                createFlow = .recover
            }
        }
        .fullScreenCover(isPresented: Bindable(vm).showPaywall) {
            PaywallContainer()
        }
        .fullScreenCover(item: $createFlow) { mode in
            CreatePersonaFlow(
                mode: mode,
                personaService: personaService,
                personaRepository: personaRepo,
                pendingJobStore: pendingJobStore,
                onDismiss: { createFlow = nil },
                onCreationSuccess: prepareForPersonaReplacement
            )
        }
        .aiConsentPrompt(consentRequest)
    }

    private func prepareForPersonaReplacement() {
        let userCount = chatRepository.messages.lazy.filter { $0.role == .user }.count
        UserDefaultsChatQuotaLedger().carry(userCount)
        chatTurns.cancelAll()
        chatRepository.deleteAllLocalMessages()
        memories.resetForDelete()
        personaSelfFacts.resetForDelete()
    }

    private var chatContent: some View {
        Group {
            if #available(iOS 26, *) {
                // A safe-area bar extends the native scroll edge effect behind
                // the composer while keeping the latest message above it.
                messageList
                    .safeAreaBar(edge: .bottom, spacing: 0) { composer }
            } else {
                messageList
                    .safeAreaInset(edge: .bottom, spacing: 0) { composer }
            }
        }
        .background(Theme.Ink.surface)
        .fullScreenCover(isPresented: $presentingCamera) {
            ChatCameraView(
                onSend: { jpegData, mimeType in
                    presentingCamera = false
                    vm.sendPhoto(jpegData: jpegData, mimeType: mimeType)
                },
                onCancel: { presentingCamera = false }
            )
        }
        .onChange(of: presentingCamera, initial: false) { _, isPresented in
            vm.isComposingPhoto = isPresented
        }
    }

    private var composer: some View {
        ComposerView(
            text: Bindable(vm).composerText,
            isStreaming: vm.streamingState.isStreamInFlight,
            focused: $composerFocused,
            onSend: sendMessage,
            onCameraTap: {
                composerFocused = false
                consentRequest.perform {
                    HapticFeedback.tap(.medium)
                    presentingCamera = true
                }
            }
        )
    }

    private func sendMessage() {
        guard vm.canSend else { return }
        if !storeKit.isSubscribed && vm.isOverFreeQuota {
            vm.showPaywall = true
        } else {
            if !consentRequest.consent.isGranted { composerFocused = false }
            consentRequest.perform { vm.send() }
        }
    }

    private var messageList: some View {
        ZStack(alignment: .bottomTrailing) {
            messageScrollView
            // Keep the fixed control outside the scroll view's gestures so
            // its first tap can interrupt an ongoing scroll.
            jumpToBottomButton
                .padding(.trailing, 12)
                .padding(.bottom, 12)
        }
    }

    private var messageScrollView: some View {
        ScrollView {
            LazyVStack(spacing: 4) {
                if vm.hasLoaded && vm.messages.isEmpty {
                    ChatWelcomeBanner(personaName: personaRepo.persona?.displayName ?? "your persona")
                        .padding(.horizontal, 24)
                        .padding(.top, 12)
                }
                ForEach(rows) { row in
                    switch row {
                    case .timestamp(let date):
                        TimestampLabel(date: date)
                            .padding(.vertical, 8)
                            .id(row.id)
                    case .message(let message, let isLastInRun):
                        VStack(spacing: 0) {
                            messageRow(message: message, isLastInRun: isLastInRun)
                            if let failure = vm.replyFailureRow, failure.afterMessageId == message.id {
                                ReplyFailureRow(
                                    text: failure.text,
                                    onTryAgain: failure.canRetry ? {
                                        consentRequest.perform { vm.retryReply() }
                                    } : nil
                                )
                            }
                        }
                        .padding(.top, message.role == previousRole(beforeId: message.id) ? 2 : 8)
                        .id(row.id)
                    }
                }
                streamingCell
                    .id("streaming")
            }
            .padding(.top, 12)
            .padding(.bottom, 12)
        }
        .softScrollEdges()
        // A list that cannot drag cannot swipe the keyboard away.
        .scrollBounceBehavior(composerFocused ? .always : .basedOnSize)
        .defaultScrollAnchor(.bottom)
        .defaultScrollAnchor(vm.messages.isEmpty ? .top : .bottom, for: .alignment)
        .scrollPosition($scrollPosition, anchor: .bottom)
        .scrollDismissesKeyboard(.interactively)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            // SwiftUI can report a zero-height viewport during initial layout.
            // Keep the jump button hidden until there is a viewport to measure.
            guard geometry.containerSize.height > 0 else { return true }
            // Distance from current scroll position to the very bottom of
            // the content. 120pt threshold hides the jump button as soon
            // as the user is "close enough" — anything tighter feels
            // flickery during bubble pacing.
            // The visible rect includes safe-area bars and the extra top
            // inset used to bottom-align a short conversation. Exclude the
            // bottom bar to measure against the unobscured message area.
            let visibleBottom = geometry.visibleRect.maxY - geometry.contentInsets.bottom
            return geometry.contentSize.height - visibleBottom <= 120
        } action: { _, nearBottom in
            isNearBottom = nearBottom
        }
        .onChange(of: vm.hasLoaded) { _, loaded in
            // `defaultScrollAnchor(.bottom)` resolves before bootstrap
            // populates messages — re-assert the .bottom edge once history
            // lands so the first frame isn't an empty viewport.
            if loaded { scrollToBottom(animated: false) }
        }
        .onChange(of: vm.messages.count) { oldCount, _ in
            // Include the first send in a new conversation. Initial history
            // loads snap without animation, just like the hasLoaded handler.
            if vm.hasLoaded { scrollToBottom(animated: oldCount > 0) }
        }
        .onChange(of: vm.streamingState.phase) { _, _ in scrollToBottom() }
        .onChange(of: composerFocused) { _, isFocused in
            if isFocused { scrollToBottom() }
        }
        .onDisappear { scrollTask?.cancel() }
    }

    @ViewBuilder
    private func messageRow(message: ChatMessage, isLastInRun: Bool) -> some View {
        let pills = vm.lastTurnPills?.messageId == message.id ? vm.lastTurnPills?.texts ?? [] : []
        #if DEBUG
        let selfFactPills = vm.lastTurnSelfFactPills?.messageId == message.id
            ? vm.lastTurnSelfFactPills?.texts ?? []
            : []
        #else
        let selfFactPills: [String] = []
        #endif
        if pills.isEmpty && selfFactPills.isEmpty {
            bubble(message: message, isLastInRun: isLastInRun)
        } else {
            VStack(spacing: 6) {
                bubble(message: message, isLastInRun: isLastInRun)
                ForEach(pills, id: \.self) { text in
                    MemorySavedPill(text: text) {
                        HapticFeedback.tap()
                        showMemories = true
                    }
                    .transition(.opacity)
                }
                #if DEBUG
                ForEach(selfFactPills, id: \.self) { text in
                    SelfFactSavedPill(text: text)
                        .transition(.opacity)
                }
                #endif
            }
            .animation(.easeOut(duration: 0.25), value: pills + selfFactPills)
        }
    }

    private func bubble(message: ChatMessage, isLastInRun: Bool) -> some View {
        let caption = vm.deliveryCaption(for: message)
        return MessageBubbleView(
            message: message,
            isLastInRun: isLastInRun,
            deliveryCaption: caption,
            onRetry: caption == nil ? nil : {
                consentRequest.perform { vm.retry(messageId: message.id) }
            }
        )
    }

    @ViewBuilder
    private var jumpToBottomButton: some View {
        Button(action: jumpToLatestMessage) {
            Image(systemName: "chevron.down")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.Ink.textPrimary)
                .frame(width: 36, height: 36)
                .background(
                    Circle()
                        .fill(Theme.Ink.card)
                        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                )
                .overlay(
                    Circle().strokeBorder(Theme.Ink.separatorStrong, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .opacity(isNearBottom ? 0 : 1)
        .scaleEffect(isNearBottom ? 0.85 : 1)
        .animation(.smooth(duration: 0.2), value: isNearBottom)
        .allowsHitTesting(!isNearBottom)
        .accessibilityLabel("Jump to latest message")
    }

    @ViewBuilder
    private var streamingCell: some View {
        switch vm.streamingState.phase {
        case .idle:
            EmptyView()
        case .thinking:
            TypingIndicatorRow()
                .padding(.top, 6)
                .transition(.opacity)
        case .sendingPhoto:
            SendingPhotoIndicatorRow()
                .padding(.top, 6)
                .transition(.opacity)
        }
    }

    // MARK: - Row layout

    private enum Row: Identifiable {
        case timestamp(Date)
        case message(ChatMessage, isLastInRun: Bool)

        var id: String {
            switch self {
            case .timestamp(let d): return "ts-\(d.timeIntervalSince1970)"
            case .message(let m, _): return m.id
            }
        }
    }

    private var rows: [Row] {
        let messages = vm.messages
        guard !messages.isEmpty else { return [] }
        var out: [Row] = []
        var lastDate: Date?
        let gap: TimeInterval = 60 * 5
        for (i, msg) in messages.enumerated() {
            if let last = lastDate {
                if msg.createdAt.timeIntervalSince(last) > gap {
                    out.append(.timestamp(msg.createdAt))
                }
            } else {
                out.append(.timestamp(msg.createdAt))
            }
            let next = i + 1 < messages.count ? messages[i + 1] : nil
            let isLastInRun = next?.role != msg.role
            out.append(.message(msg, isLastInRun: isLastInRun))
            lastDate = msg.createdAt
        }
        return out
    }

    private func previousRole(beforeId id: String) -> ChatMessage.Role? {
        let messages = vm.messages
        guard let idx = messages.firstIndex(where: { $0.id == id }), idx > 0 else { return nil }
        return messages[idx - 1].role
    }

    private func jumpToLatestMessage() {
        HapticFeedback.tap()
        scrollTask?.cancel()
        guard !vm.messages.isEmpty else { return }
        // Existing messages are already laid out. An explicit tap should
        // take over immediately rather than wait for the automatic passes.
        scrollToBottomNow(animated: true)
    }

    private func scrollToBottom(animated: Bool = true) {
        // Bubble pacing fires .onChange in rapid succession; cancel any
        // in-flight scroll Task so animations don't compound. Also reused
        // for the unanimated initial snap after bootstrap so both paths
        // share the same cancellation slot.
        scrollTask?.cancel()
        guard !vm.messages.isEmpty else { return }
        scrollTask = Task { @MainActor in
            // LazyVStack hasn't realized a freshly-appended row at the instant
            // .onChange fires; one frame of slack lets layout catch up.
            try? await Task.sleep(for: .milliseconds(16))
            guard !Task.isCancelled else { return }
            scrollToBottomNow(animated: animated)
            // Photo bubbles decode their image inside `.task(id:)` and grow
            // ~240pt after first render. A second pass catches that growth
            // (and is a visual no-op for plain text bubbles already at the
            // bottom).
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            scrollToBottomNow(animated: animated)
        }
    }

    private func scrollToBottomNow(animated: Bool) {
        if animated {
            withAnimation(.smooth(duration: 0.22)) {
                scrollPosition.scrollTo(edge: .bottom)
            }
        } else {
            scrollPosition.scrollTo(edge: .bottom)
        }
    }
}

private struct PaywallContainer: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(StoreKitService.self) private var storeKit

    var body: some View {
        Color.clear
            .requiresPremium()
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.top, 8)
                .padding(.leading, 8)
            }
            .onChange(of: storeKit.isSubscribed) { _, subscribed in
                if subscribed { dismiss() }
            }
    }
}

#if DEBUG
/// DEBUG-only twin of `MemorySavedPill` — wrench glyph + dashed capsule
/// make it visually distinct from production memory pills.
private struct SelfFactSavedPill: View {
    let text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Theme.Ink.textTertiary)
            Text("Self-fact saved · \(text)")
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textTertiary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            Capsule(style: .continuous)
                .strokeBorder(
                    Theme.Ink.separatorStrong,
                    style: StrokeStyle(lineWidth: 0.5, dash: [3, 2])
                )
        )
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .accessibilityLabel("Persona self-fact saved (DEBUG): \(text)")
    }
}
#endif

private struct TimestampLabel: View {
    let date: Date
    var body: some View {
        Text(formatted)
            .font(.caption2.weight(.medium))
            .foregroundStyle(Theme.Ink.textTertiary)
            .frame(maxWidth: .infinity)
    }

    private var formatted: String {
        let f = DateFormatter()
        if Calendar.current.isDateInToday(date) {
            f.dateFormat = "h:mm a"
        } else if Calendar.current.isDateInYesterday(date) {
            return "Yesterday \(date.formatted(date: .omitted, time: .shortened))"
        } else {
            f.dateFormat = "EEE h:mm a"
        }
        return f.string(from: date)
    }
}

#if DEBUG
private struct ChatPreviewHost: View {
    let messages: [ChatMessage]
    let persona: Persona?
    let memories: [Memory]
    var streamingPhase: ChatStreamingState.Phase = .idle
    var savedMemoryTexts: [String] = []

    private let container = PreviewSupport.makeContainer()
    private let auth = AuthService.preview()
    private let palette = Palette()

    var body: some View {
        let memoryRepo = PreviewSupport.memoryRepo(container: container, seed: memories)
        let selfFactRepo = PreviewSupport.personaSelfFactRepo(container: container)
        let personaRepo = PreviewSupport.personaRepo(container: container, persona: persona)
        let chatRepo = PreviewSupport.chatRepo(
            container: container,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo,
            seed: messages
        )
        let chatTurns = PreviewSupport.chatTurns(
            chat: chatRepo,
            persona: personaRepo,
            memories: memoryRepo,
            personaSelfFacts: selfFactRepo
        )
        let vm = ChatViewModel(chat: chatRepo, persona: personaRepo, auth: auth, turns: chatTurns)
        vm.setForPreview(streamingPhase: streamingPhase, savedMemoryTexts: savedMemoryTexts)
        return ChatView(previewViewModel: vm)
            .environment(personaRepo)
            .environment(chatRepo)
            .environment(chatTurns)
            .environment(memoryRepo)
            .environment(selfFactRepo)
            .environment(auth)
            .environment(palette)
            .environment(PersonaService(backend: MockPersonaBackend()))
            .environment(PendingPersonaJobStore(container: container))
            .environment(StoreKitService())
            .preferredColorScheme(.dark)
    }
}

#Preview("With messages") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation,
        persona: .preview,
        memories: Memory.previewSet
    )
}

#Preview("Empty chat") {
    ChatPreviewHost(
        messages: [],
        persona: .preview,
        memories: []
    )
}

#Preview("Saved memories") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation,
        persona: .preview,
        memories: [],
        savedMemoryTexts: [
            "Prefers taking a walk after lunch.",
            "Enjoys reading at the neighborhood bookshop on quiet weekend mornings, especially when there is time to sit by the window with a coffee and a new novel."
        ]
    )
}

#Preview("Saved memories · large text") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation,
        persona: .preview,
        memories: [],
        savedMemoryTexts: [
            "Prefers taking a walk after lunch.",
            "Enjoys reading at the neighborhood bookshop on quiet weekend mornings, especially when there is time to sit by the window with a coffee and a new novel."
        ]
    )
    .dynamicTypeSize(.accessibility3)
}

#Preview("Long thread") {
    let base = Date().addingTimeInterval(-86_400 * 2)
    let assistantTexts = [
        "okay good morning :)",
        "missed you yesterday",
        "what's the plan today?",
        "love that",
        "you sleeping ok lately?",
        "send me one good thing from this week",
    ]
    let userTexts = [
        "hey hey",
        "had a long one. recovering",
        "deep work then a walk",
        "thanks <3",
        "kind of, kind of not",
        "the new bookshop on the corner is cute",
    ]
    var msgs: [ChatMessage] = []
    for i in 0..<assistantTexts.count {
        let t1 = base.addingTimeInterval(Double(i * 600))
        msgs.append(
            ChatMessage(
                id: "a-\(i)", role: .assistant, text: assistantTexts[i],
                createdAt: t1, clientCreatedAt: t1, status: .sent, meta: nil
            )
        )
        let t2 = t1.addingTimeInterval(60)
        msgs.append(
            ChatMessage(
                id: "u-\(i)", role: .user, text: userTexts[i],
                createdAt: t2, clientCreatedAt: t2, status: .sent, meta: nil
            )
        )
    }
    return ChatPreviewHost(messages: msgs, persona: .preview, memories: [])
}

#Preview("Sending & failed") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation + ChatMessage.previewSendingFailedPair,
        persona: .preview,
        memories: []
    )
}

#Preview("Delivery failures") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation + ChatMessage.previewDeliveryFailures,
        persona: .preview,
        memories: []
    )
}

#Preview("Daily cap") {
    let date = Date().addingTimeInterval(-20)
    let capped = ChatMessage(
        id: "cap1", role: .user, text: "good morning!",
        createdAt: date, clientCreatedAt: date,
        status: .failed, meta: ChatMessage.Meta(kind: nil, responseId: "cap1"),
        failure: ChatMessage.Failure(.reply, code: "daily_message_limit")
    )
    return ChatPreviewHost(
        messages: ChatMessage.previewConversation + [capped],
        persona: .preview,
        memories: []
    )
}

#Preview("Persona is writing") {
    ChatPreviewHost(
        messages: ChatMessage.previewConversation,
        persona: .preview,
        memories: [],
        streamingPhase: .thinking
    )
}
#endif
