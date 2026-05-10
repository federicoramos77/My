import SwiftUI

struct NotifyView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let onContinue: () -> Void

    @State private var iconAppeared = false
    @State private var textAppeared = false
    @State private var isRequesting = false

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 600
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.18))
                        .frame(width: 140, height: 140)
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                .scaleEffect(iconAppeared ? 1 : 0.7)
                .opacity(iconAppeared ? 1 : 0)

                VStack(spacing: 12) {
                    Text("Let \(name) text you")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("Turn on notifications so messages from \(name) feel like they're coming from a real person — not buried in the app.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 36)
                .opacity(textAppeared ? 1 : 0)
                .offset(y: textAppeared ? 0 : 12)

                Spacer()

                VStack(spacing: 12) {
                    PrimaryButton(title: "Notify me", isLoading: isRequesting) {
                        HapticFeedback.tap()
                        Task { await requestAndContinue() }
                    }
                    Button {
                        HapticFeedback.tap(.light)
                        onContinue()
                    } label: {
                        Text("Not now")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .padding(.vertical, 8)
                    }
                    .disabled(isRequesting)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await push.refresh()
            if push.authStatus != .undetermined {
                onContinue()
                return
            }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { iconAppeared = true }
            withAnimation(.smooth(duration: 0.45).delay(0.2)) { textAppeared = true }
        }
    }

    private func requestAndContinue() async {
        isRequesting = true
        await push.requestAuthorizationIfNeeded()
        isRequesting = false
        onContinue()
    }

    private var name: String {
        vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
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
        personaRepository: repo,
        pendingJobStore: PendingPersonaJobStore(container: container)
    )
    vm.generatedPersona = .preview
    vm.input.displayName = Persona.preview.displayName
    return NavigationStack {
        NotifyView(onContinue: {})
            .environment(vm)
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}
#endif
