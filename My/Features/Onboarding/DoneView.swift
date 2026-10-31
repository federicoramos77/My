import SwiftUI

struct DoneView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    let onSayHi: () -> Void

    @State private var cardAppeared = false
    @State private var headshotAppeared = false
    @State private var textAppeared = false
    @State private var showLastRegenerateConfirm = false
    @State private var consentRequest = AIConsentRequest()

    private var isRegenerating: Bool {
        vm.regenerationPhase == .regenerating
    }

    private var regenerationError: String? {
        if case .failed(let message) = vm.regenerationPhase { return message }
        return nil
    }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 700
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer(minLength: 24)

                heroComposition
                    .padding(.horizontal, 32)

                VStack(spacing: 10) {
                    Text("Meet \(name)")
                        .font(Theme.Typography.serif(size: 36, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(taglineText)
                        .font(Theme.Typography.serifItalic(size: 16))
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 32)
                }
                .padding(.top, 36)
                .opacity(textAppeared ? 1 : 0)
                .offset(y: textAppeared ? 0 : 12)

                Spacer(minLength: 24)

                actionStack
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(.smooth(duration: 0.55)) { cardAppeared = true }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.7).delay(0.25)) {
                headshotAppeared = true
            }
            withAnimation(.smooth(duration: 0.45).delay(0.4)) { textAppeared = true }
        }
        .confirmationDialog(
            "This is your last regenerate",
            isPresented: $showLastRegenerateConfirm,
            titleVisibility: .visible
        ) {
            Button("Continue") {
                HapticFeedback.tap()
                regenerateImages()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("After this, the photos are locked.")
        }
        .aiConsentPrompt(consentRequest)
    }

    private func regenerateImages() {
        consentRequest.perform {
            Task { await vm.regenerateImages(uid: auth.currentUid ?? "anonymous") }
        }
    }

    private var heroComposition: some View {
        PersonaImage(
            kind: .fullbody,
            displayName: vm.input.trimmedDisplayName,
            size: 260,
            aspectRatio: 1.42,
            cornerRadius: 28
        )
        .shadow(color: palette.accentDeep.opacity(0.40), radius: 32, x: 0, y: 16)
        .shadow(color: .black.opacity(0.55), radius: 18, x: 0, y: 10)
        .opacity(isRegenerating ? 0.45 : 1)
        .overlay(alignment: .bottomLeading) {
            headshotInset
                .offset(x: -28, y: 28)
        }
        .overlay {
            if isRegenerating {
                ProgressView()
                    .tint(palette.accent)
                    .scaleEffect(1.3)
            }
        }
        .scaleEffect(cardAppeared ? 1 : 0.88)
        .opacity(cardAppeared ? 1 : 0)
    }

    private var headshotInset: some View {
        PersonaImage(
            kind: .headshot,
            displayName: vm.input.trimmedDisplayName,
            size: 96
        )
        .padding(5)
        .background(Circle().fill(Theme.Ink.surface))
        .shadow(color: palette.accent.opacity(0.45), radius: 18, x: 0, y: 0)
        .shadow(color: .black.opacity(0.55), radius: 10, x: 0, y: 6)
        .scaleEffect(headshotAppeared ? 1 : 0.55)
        .opacity(headshotAppeared ? 1 : 0)
    }

    private var actionStack: some View {
        VStack(spacing: 14) {
            if let regenerationError {
                Text(regenerationError)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 8)
            }

            PrimaryButton(title: "Say hi to \(name)") {
                HapticFeedback.success()
                onSayHi()
            }

            regenerateControl
        }
    }

    @ViewBuilder
    private var regenerateControl: some View {
        let count = vm.generatedPersona?.regenerateCount ?? 0
        if count >= 3 {
            Text("Regenerate limit reached.")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.vertical, 8)
        } else {
            Button {
                HapticFeedback.tap()
                if count == 2 {
                    showLastRegenerateConfirm = true
                } else {
                    regenerateImages()
                }
            } label: {
                HStack(spacing: 6) {
                    if isRegenerating {
                        ProgressView()
                            .controlSize(.small)
                            .tint(Theme.Ink.textSecondary)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    Text(isRegenerating ? "Regenerating…" : "Don't love the photos? Regenerate")
                        .font(.system(size: 14, weight: .medium))
                }
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.vertical, 8)
            }
            .disabled(isRegenerating)
        }
    }

    private var name: String {
        vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
    }

    private var taglineText: String {
        if let p = vm.generatedPersona, let tagline = p.displayTagline {
            return tagline
        }
        if let p = vm.generatedPersona {
            return "\(p.relationship.label) · \(p.textingStyle.label)"
        }
        return "Ready when you are."
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    var previewImages: [PersonaImageKind: UIImage] = [:]
    if let head = UIImage(named: "example-1-headshot") {
        previewImages[.headshot] = head
    }
    if let body = UIImage(named: "example-1-fullbody") {
        previewImages[.fullbody] = body
    }
    repo.setImagesForPreview(previewImages)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo,
        pendingJobStore: PendingPersonaJobStore(container: container)
    )
    vm.generatedPersona = .preview
    vm.input.displayName = Persona.preview.displayName
    return NavigationStack {
        DoneView(onSayHi: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(repo)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
