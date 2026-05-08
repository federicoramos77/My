import SwiftUI

struct DoneView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    let onSayHi: () -> Void

    @State private var appeared = false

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

            VStack(spacing: 28) {
                Spacer()

                VStack(spacing: 22) {
                    HStack(alignment: .center, spacing: 16) {
                        PersonaImage(
                            kind: .headshot,
                            displayName: vm.input.trimmedDisplayName,
                            size: 132
                        )
                        .shadow(color: palette.accentDeep.opacity(0.30), radius: 18, x: 0, y: 8)

                        PersonaImage(
                            kind: .fullbody,
                            displayName: vm.input.trimmedDisplayName,
                            size: 140,
                            aspectRatio: 1.5,
                            cornerRadius: 24
                        )
                        .shadow(color: palette.accentDeep.opacity(0.30), radius: 18, x: 0, y: 8)
                    }
                    .opacity(isRegenerating ? 0.45 : 1)
                    .overlay {
                        if isRegenerating {
                            ProgressView()
                                .tint(palette.accent)
                                .scaleEffect(1.3)
                        }
                    }
                    .scaleEffect(appeared ? 1 : 0.8)
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 6) {
                        Text(name)
                            .font(Theme.Typography.serif(size: 34, weight: .medium))
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
                }

                Spacer()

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

                    Button {
                        HapticFeedback.tap()
                        Task {
                            await vm.regenerateImages(
                                uid: auth.currentUid ?? "anonymous"
                            )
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
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(.smooth(duration: 0.6)) {
                appeared = true
            }
        }
    }

    private var name: String {
        vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
    }

    private var subtitle: String {
        guard let p = vm.generatedPersona else { return "Ready when you are." }
        return "\(p.relationship.label) · \(p.textingStyle.label)"
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo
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
