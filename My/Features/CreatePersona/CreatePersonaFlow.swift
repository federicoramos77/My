import SwiftUI

/// Shared custom creation, presented over onboarding or chat.
///
/// - `.fresh`: warning → questionnaire → generating. On success, replaces the
///   current persona and starts a fresh conversation.
/// - `.recover`: a kill mid-create resumed over chat (the old persona still
///   exists, so this is reached from `ChatView`, not the onboarding route). The
///   path starts at `.generating` in attach-existing mode.
struct CreatePersonaFlow: View {
    enum Mode: String, Identifiable, Equatable {
        case fresh, recover, onboarding, onboardingRecovery
        var isRecovery: Bool { self == .recover || self == .onboardingRecovery }
        var isOnboarding: Bool { self == .onboarding || self == .onboardingRecovery }
        var id: String { rawValue }
    }

    let mode: Mode
    let onDismiss: () -> Void
    let onComplete: (() -> Void)?

    @Environment(PersonaRepository.self) private var personaRepository

    @State private var vm: OnboardingViewModel
    @State private var path: [CreateStep]

    init(
        mode: Mode,
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        onDismiss: @escaping () -> Void,
        onComplete: (() -> Void)? = nil,
        onCreationSuccess: @escaping @MainActor () -> Void = {}
    ) {
        self.mode = mode
        self.onDismiss = onDismiss
        self.onComplete = onComplete
        _vm = State(initialValue: OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository,
            pendingJobStore: pendingJobStore,
            onCreationSuccess: onCreationSuccess
        ))
        _path = State(initialValue: mode.isRecovery ? [.generating] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: CreateStep.self) { step in
                    destination(for: step)
                        .toolbar {
                            if step != .generating && step != .done {
                                ToolbarItem(placement: .topBarTrailing) {
                                    Button("Cancel", action: onDismiss)
                                }
                            }
                        }
                }
        }
        .environment(vm)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var root: some View {
        if mode.isRecovery {
            Theme.Ink.surface.ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
        } else {
            CreateWarningView(
                currentPersonaName: mode.isOnboarding ? nil : personaRepository.persona?.displayName,
                onContinue: { path.append(.name) },
                onCancel: { onDismiss() }
            )
        }
    }

    @ViewBuilder
    private func destination(for step: CreateStep) -> some View {
        switch step {
        case .name:
            PersonaNameView(onNext: { path.append(.relationship) })
        case .relationship:
            PersonaRelationshipView(onNext: { path.append(.personality) })
        case .personality:
            PersonaPersonalityView(onNext: { path.append(.interests) })
        case .interests:
            PersonaInterestsView(onNext: { path.append(.notes) })
        case .notes:
            PersonaNotesView(onNext: { path.append(.style) })
        case .style:
            PersonaStyleView(onNext: { path.append(.appearance) })
        case .appearance:
            PersonaAppearanceView(onNext: { path.append(.review) })
        case .review:
            PersonaReviewView(onConfirm: { path.append(.generating) })
        case .generating:
            GeneratingView(
                attachExistingJob: mode.isRecovery,
                onComplete: { path.append(.done) },
                onCancel: { Task { if await vm.cancelCreate() { onDismiss() } } },
                cancelTitle: mode.isOnboarding ? "Choose a ready-made persona instead" : "Cancel"
            )
        case .done:
            DoneView(onSayHi: { finishSuccess() })
        }
    }

    /// Replacement cleanup runs before the VM saves the new persona, so
    /// closing the app on the reveal screen cannot retain the old conversation.
    private func finishSuccess() {
        if mode.isOnboarding {
            onComplete?()
            return
        }
        onDismiss()
    }

}
