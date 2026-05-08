import SwiftUI

struct ChatView: View {
    @State private var vm: ChatViewModel
    @State private var showSettings: Bool = false
    @State private var showMemories: Bool = false
    @State private var presentingCamera: Bool = false

    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push

    init(chat: ChatRepository, persona: PersonaRepository, auth: AuthService, memories: MemoryRepository) {
        _vm = State(initialValue: ChatViewModel(chat: chat, persona: persona, auth: auth, memories: memories))
    }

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
                .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
                .toolbarColorScheme(.dark, for: .navigationBar)
                .sheet(isPresented: $showSettings) {
                    SettingsSheet()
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
        }
        .task {
            await vm.bootstrap()
        }
        .task {
            await push.requestAuthorizationIfNeeded()
        }
    }

    private var chatContent: some View {
        VStack(spacing: 0) {
            messageList
            ComposerView(
                text: Binding(
                    get: { vm.composerText },
                    set: { vm.composerText = $0 }
                ),
                isStreaming: vm.streamingState.isStreamInFlight,
                onSend: vm.send,
                onCameraTap: { presentingCamera = true }
            )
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
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(rows) { row in
                        switch row {
                        case .timestamp(let date):
                            TimestampLabel(date: date)
                                .padding(.vertical, 8)
                                .id(row.id)
                        case .message(let message, let isLastInRun):
                            messageRow(message: message, isLastInRun: isLastInRun)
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
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: vm.messages.last?.id) { _, _ in scrollToBottom(proxy) }
            .onChange(of: vm.streamingState.phase) { _, _ in scrollToBottom(proxy) }
            .onAppear {
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(80))
                    scrollToBottom(proxy, animated: false)
                }
            }
        }
    }

    @ViewBuilder
    private func messageRow(message: ChatMessage, isLastInRun: Bool) -> some View {
        let pills = vm.lastTurnPills?.messageId == message.id ? vm.lastTurnPills?.texts ?? [] : []
        if pills.isEmpty {
            MessageBubbleView(message: message, isLastInRun: isLastInRun)
        } else {
            VStack(spacing: 6) {
                MessageBubbleView(message: message, isLastInRun: isLastInRun)
                ForEach(pills, id: \.self) { text in
                    MemorySavedPill(text: text) {
                        HapticFeedback.tap()
                        showMemories = true
                    }
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: pills)
        }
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
        case .error(let message):
            HStack {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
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

    private func scrollToBottom(_ proxy: ScrollViewProxy, animated: Bool = true) {
        let target: String
        if vm.streamingState.isActive {
            target = "streaming"
        } else if let last = vm.messages.last {
            target = last.id
        } else {
            return
        }
        if animated {
            withAnimation(.smooth(duration: 0.22)) {
                proxy.scrollTo(target, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(target, anchor: .bottom)
        }
    }
}

private struct MemorySavedPill: View {
    let text: String
    let onTap: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "sparkle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(palette.accent)
                Text("Memory saved · \(text)")
                    .font(.footnote)
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 10)
            .background(
                Capsule(style: .continuous)
                    .fill(Theme.Ink.card.opacity(0.5))
            )
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
        .accessibilityLabel("Memory saved: \(text). Tap to manage memories.")
    }
}

private struct TimestampLabel: View {
    let date: Date
    var body: some View {
        Text(formatted)
            .font(.system(size: 11, weight: .medium))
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
