import SwiftUI

struct GeneratingView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let attachExistingJob: Bool
    let onComplete: () -> Void
    let onCancel: (() -> Void)?
    let cancelTitle: String
    
    @State private var isRequestingPush = false
    @State private var consentRequest = AIConsentRequest()
    
    init(
        attachExistingJob: Bool = false,
        onComplete: @escaping () -> Void,
        onCancel: (() -> Void)? = nil,
        cancelTitle: String = "Cancel"
    ) {
        self.attachExistingJob = attachExistingJob
        self.onComplete = onComplete
        self.onCancel = onCancel
        self.cancelTitle = cancelTitle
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
                
                if vm.generationPhase == .generating {
                    Text("This usually takes just a few minutes...")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                        .padding(.bottom, vm.hasLiveActivity || shouldOfferPushOptIn || shouldShowPushEnabledConfirmation ? 0 : 32)
                        .transition(.opacity)
                }
                
                if vm.hasLiveActivity, vm.generationPhase == .generating {
                    Label("You can leave My. Follow progress on your Lock Screen.", systemImage: "platter.filled.bottom.iphone")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                        .padding(.bottom, showCancelControls ? 0 : 32)
                }

                if shouldOfferPushOptIn {
                    PrimaryButton(title: "Notify me when ready", isLoading: isRequestingPush) {
                        HapticFeedback.tap()
                        Task { await requestPush() }
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, showCancelControls ? 0 : 32)
                } else if shouldShowPushEnabledConfirmation {
                    HStack(spacing: 8) {
                        Image(systemName: "bell.badge.fill")
                            .foregroundStyle(palette.accent)
                        Text("We'll notify you when \(name) is ready.")
                            .font(.footnote)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, showCancelControls ? 0 : 32)
                    .transition(.opacity)
                }
                
                if showCancelControls {
                    Button {
                        HapticFeedback.tap()
                        onCancel?()
                    } label: {
                        Text(vm.isCancelling ? "Cancelling…" : cancelTitle)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .padding(.vertical, 10)
                            .padding(.horizontal, 28)
                            .background(Theme.Ink.card, in: Capsule())
                    }
                    .disabled(vm.isCancelling)
                    .padding(.bottom, 24)
                    .transition(.opacity)
                }
                
                if let error = vm.cancellationError {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                if case .failed(let message) = vm.generationPhase {
                    VStack(spacing: 12) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        PrimaryButton(title: "Try again", isEnabled: !vm.isCancelling) {
                            HapticFeedback.tap()
                            consentRequest.perform {
                                Task { await vm.retry(uid: auth.currentUid ?? "anonymous") }
                            }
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
        .aiConsentPrompt(consentRequest)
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
                GeneratingSubhead(gender: vm.input.gender)
            case .complete, .failed:
                EmptyView()
        }
    }
    
    private var name: String {
        let trimmed = vm.input.trimmedDisplayName
        return trimmed.isEmpty ? vm.input.gender.objectPronoun : trimmed
    }
    
    private var shouldOfferPushOptIn: Bool {
        !vm.hasLiveActivity
            && vm.generationPhase == .generating
            && push.authStatus == .undetermined
    }
    
    private var shouldShowPushEnabledConfirmation: Bool {
        !vm.hasLiveActivity
            && vm.generationPhase == .generating
            && (push.authStatus == .granted || push.authStatus == .provisional)
    }
    
    private var showCancelControls: Bool {
        guard onCancel != nil else { return false }
        // Creation has already incurred generation costs. Only offer an exit
        // after failure, when the user may need an alternative to retrying.
        switch vm.generationPhase {
            case .failed: return true
            case .idle, .generating, .complete: return false
        }
    }
    
    private func requestPush() async {
        isRequestingPush = true
        await push.requestAuthorizationIfNeeded()
        isRequestingPush = false
    }
}

/// Rotates through `GeneratingCopy.steps` beneath the halo: cross-fades one line
/// into the next on a fixed cadence and holds on the final line. The visible
/// index lives in this view's own `@State`, advanced only by its timer — so
/// unrelated re-evaluations of `GeneratingView` (push status, button taps)
/// can't reset the line or replay its transition. It simply rotates the text.
private struct GeneratingSubhead: View {
    let gender: Gender
    private var steps: [String] { GeneratingCopy.steps(for: gender) }
    @State private var index = 0
    
    var body: some View {
        Text(steps[index])
            .contentTransition(.opacity)
            .task {
                while index < steps.count - 1 {
                    try? await Task.sleep(for: .seconds(GeneratingCopy.stepInterval))
                    if Task.isCancelled { return }
                    withAnimation(.easeInOut(duration: 0.4)) {
                        index += 1
                    }
                }
            }
    }
}

#if DEBUG
#Preview("Live Activity") {
    let vm = OnboardingViewModel.preview()
    vm.input.displayName = "Mira"
    vm.generationPhase = .generating
    vm.hasLiveActivity = true
    return NavigationStack {
        GeneratingView(onComplete: {}, onCancel: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}

#Preview("Notification fallback") {
    let vm = OnboardingViewModel.preview()
    vm.input.displayName = "Mira"
    vm.generationPhase = .generating
    return NavigationStack {
        GeneratingView(onComplete: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}
#endif
