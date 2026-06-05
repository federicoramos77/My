import SwiftUI

struct GeneratingView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let attachExistingJob: Bool
    let onComplete: () -> Void
    let onRetry: () -> Void

    @State private var isRequestingPush = false
    @State private var copyAnchor: Date = .init()

    init(attachExistingJob: Bool = false, onComplete: @escaping () -> Void, onRetry: @escaping () -> Void) {
        self.attachExistingJob = attachExistingJob
        self.onComplete = onComplete
        self.onRetry = onRetry
    }

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 600
            )
            .ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()
                PersonaGeneratingHalo(
                    displayName: vm.input.trimmedDisplayName,
                    accent: palette.accent,
                    accentSoft: palette.accentSoft
                )

                VStack(spacing: 10) {
                    Text(headline)
                        .font(Theme.Typography.serif(size: 22, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.Ink.textPrimary)
                    subheadView
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)

                Spacer()

                if shouldOfferPushOptIn {
                    PrimaryButton(title: "Notify me when ready", isLoading: isRequestingPush) {
                        HapticFeedback.tap()
                        Task { await requestPush() }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                } else if shouldShowPushEnabledConfirmation {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(palette.accent)
                        Text("We'll notify you when \(name) is ready.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 32)
                    .transition(.opacity)
                }

                if case .failed(let message) = vm.generationPhase {
                    VStack(spacing: 12) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        PrimaryButton(title: "Try again") {
                            HapticFeedback.tap()
                            Task { await vm.retry(uid: auth.currentUid ?? "anonymous") }
                        }
                        .padding(.horizontal, 24)
                    }
                    .padding(.bottom, 32)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await push.refresh()
            guard vm.generationPhase == .idle else { return }
            if attachExistingJob {
                await vm.attachExistingCreateJob(uid: auth.currentUid ?? "anonymous")
            } else {
                await vm.generate(uid: auth.currentUid ?? "anonymous")
            }
        }
        .onChange(of: vm.generationPhase) { _, new in
            switch new {
            case .complete:
                HapticFeedback.success()
                onComplete()
            case .failed:
                HapticFeedback.error()
            case .idle, .generating:
                break
            }
        }
    }

    private var headline: String {
        switch vm.generationPhase {
        case .idle, .generating: return "Bringing \(name) to life…"
        case .complete: return "Ready."
        case .failed: return "Something went wrong."
        }
    }

    @ViewBuilder
    private var subheadView: some View {
        switch vm.generationPhase {
        case .idle, .generating:
            // The progress line is a pure function of elapsed time, so derive it
            // from a TimelineView clock — the same way `PersonaGeneratingHalo`
            // drives its animation on this screen — rather than polling a `@State`
            // index. `.periodic` ticks once per step (not per frame); `stepIndex`
            // clamps and holds on the final line until the view navigates away.
            TimelineView(.periodic(from: copyAnchor, by: GeneratingCopy.stepInterval)) { context in
                let index = GeneratingCopy.stepIndex(
                    forElapsed: context.date.timeIntervalSince(copyAnchor)
                )
                Text(GeneratingCopy.steps[index])
                    .contentTransition(.opacity)
                    .animation(.easeInOut(duration: 0.4), value: index)
            }
        case .complete, .failed:
            EmptyView()
        }
    }

    private var name: String {
        let trimmed = vm.input.trimmedDisplayName
        return trimmed.isEmpty ? "them" : trimmed
    }

    private var shouldOfferPushOptIn: Bool {
        guard push.authStatus == .undetermined else { return false }
        switch vm.generationPhase {
        case .idle, .generating: return true
        case .complete, .failed: return false
        }
    }

    private var shouldShowPushEnabledConfirmation: Bool {
        guard push.authStatus == .granted || push.authStatus == .provisional else { return false }
        switch vm.generationPhase {
        case .idle, .generating: return true
        case .complete, .failed: return false
        }
    }

    private func requestPush() async {
        isRequestingPush = true
        await push.requestAuthorizationIfNeeded()
        isRequestingPush = false
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let pendingStore = PendingPersonaJobStore(container: container)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo,
        pendingJobStore: pendingStore
    )
    vm.input.displayName = "Mira"
    return NavigationStack {
        GeneratingView(onComplete: {}, onRetry: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(repo)
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}
#endif
