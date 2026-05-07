import SwiftUI

struct ChatView: View {
    @State private var vm: ChatViewModel
    @State private var showSettings: Bool = false

    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push

    init(chat: ChatRepository, persona: PersonaRepository, auth: AuthService) {
        _vm = State(initialValue: ChatViewModel(chat: chat, persona: persona, auth: auth))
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
                onSend: vm.send
            )
        }
        .background(Theme.Ink.surface)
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
                            MessageBubbleView(message: message, isLastInRun: isLastInRun)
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
            .onChange(of: vm.renderer.displayText) { _, _ in scrollToBottom(proxy) }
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
    private var streamingCell: some View {
        switch vm.streamingState.phase {
        case .idle:
            EmptyView()
        case .thinking:
            TypingIndicatorRow()
                .padding(.top, 6)
                .transition(.opacity)
        case .typing:
            HStack {
                Text(vm.renderer.displayText.isEmpty ? " " : vm.renderer.displayText)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .padding(.vertical, Theme.Bubble.verticalPadding)
                    .padding(.horizontal, Theme.Bubble.horizontalPadding)
                    .background(
                        RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                            .fill(Theme.Ink.card)
                    )
                    .frame(maxWidth: Theme.Bubble.maxWidth, alignment: .leading)
                Spacer(minLength: 60)
            }
            .padding(.horizontal, 16)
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
