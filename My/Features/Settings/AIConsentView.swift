import SwiftUI

struct AIConsentView: View {
    @State private var consent: AIConsentStore
    @Environment(Palette.self) private var palette
    let allowsDeferral: Bool
    var onDecision: () -> Void = {}

    @MainActor
    init(consent: AIConsentStore? = nil, allowsDeferral: Bool = false,
         onDecision: @escaping () -> Void = {}) {
        _consent = State(initialValue: consent ?? .shared)
        self.allowsDeferral = allowsDeferral
        self.onDecision = onDecision
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Image(systemName: "hand.raised.fingers.spread.fill")
                    .font(.largeTitle)
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                Text("Your choice about AI")
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                Text("My uses third-party AI services to bring your persona to life. Please review what is shared before you continue.")
                    .foregroundStyle(Theme.Ink.textSecondary)

                VStack(alignment: .leading, spacing: 12) {
                    Text("OpenAI").font(.headline)
                    Text("Receives your messages and photos you send in chat, recent conversation, enabled memories, persona details and notes, time zone, and a random user ID. It creates replies, proactive messages and persona details, prepares image prompts, and checks submitted text for safety.")
                    Text("Replicate").font(.headline)
                    Text("Receives image prompts based on your conversation and persona details, generated reference images, and a random user ID to create persona and chat images. These requests use OpenAI image models hosted through Replicate.")
                }
                .padding(20)
                .background(Theme.Ink.card, in: .rect(cornerRadius: 20))

                Text("Data is sent through our Firebase backend. AI chat, moderation, image creation and proactive messages require your permission. You can decline or withdraw it at any time in Settings → AI data sharing.")
                    .foregroundStyle(Theme.Ink.textSecondary)
                NavigationLink("Read the Privacy Policy") { PrivacyView() }
                    .font(.headline)
                    .frame(minHeight: 44)

                if let record = consent.record, !consent.needsDecision {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(consent.isGranted ? "Permission granted" : "AI features are paused")
                            .font(.headline)
                        Text(record.updatedAt, format: .dateTime.month().day().year().hour().minute())
                            .font(.footnote)
                        if !consent.isGranted {
                            Text("Your saved conversations remain available. Give permission below whenever you want to use AI again.")
                        }
                    }
                    .foregroundStyle(Theme.Ink.textSecondary)
                }
                if let error = consent.syncError {
                    Text(error).foregroundStyle(Theme.Ink.textSecondary)
                    Button("Retry connection", action: synchronize)
                        .disabled(consent.isSyncing)
                }
                if consent.isSyncing {
                    ProgressView("Updating permission…")
                }

                if consent.isGranted {
                    Button("Withdraw permission", role: .destructive) { choose(.withdrawn) }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                    Text("Withdrawal stops new AI requests from this device. Work already submitted may still finish. Your choice also clears saved context for future scheduled messages when it reaches the server.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                } else {
                    Button("Agree & Continue") { choose(.granted) }
                        .font(.headline)
                        .foregroundStyle(palette.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(palette.accent, in: .rect(cornerRadius: 18))
                    if consent.needsDecision || allowsDeferral {
                        Button("Not now") { choose(.declined) }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            .padding(24)
        }
        .background(Theme.Ink.surface)
        .foregroundStyle(Theme.Ink.textPrimary)
        .navigationTitle("AI data sharing")
        .navigationBarTitleDisplayMode(.inline)
        .appNavigationBarBackground()
    }

    private func choose(_ choice: AIConsentRecord.Choice) {
        consent.choose(choice)
        synchronize()
        onDecision()
    }

    private func synchronize() {
        Task { try? await consent.synchronize() }
    }
}

#if DEBUG
#Preview("Disclosure") {
    NavigationStack {
        AIConsentView(consent: AIConsentStore(defaults: UserDefaults(suiteName: "consent.preview")!, sync: { _ in }))
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
