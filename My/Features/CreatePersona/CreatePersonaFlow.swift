import SwiftUI

/// Flow B — create-your-own, presented as a `fullScreenCover` over chat.
///
/// - `.fresh`: warning → questionnaire → generating. On success, replaces the
///   current persona and starts a fresh conversation.
/// - `.recover`: a kill mid-create resumed over chat (the old persona still
///   exists, so this is reached from `ChatView`, not the onboarding route). The
///   path starts at `.generating` in attach-existing mode.
struct CreatePersonaFlow: View {
    enum Mode: String, Identifiable, Equatable {
        case fresh, recover
        var id: String { rawValue }
    }

    let mode: Mode
    let onDismiss: () -> Void

    @Environment(PersonaRepository.self) private var personaRepository
    @Environment(ChatRepository.self) private var chat
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFacts

    @State private var vm: OnboardingViewModel
    @State private var path: [CreateStep]

    init(
        mode: Mode,
        personaService: PersonaService,
        personaRepository: PersonaRepository,
        pendingJobStore: PendingPersonaJobStore,
        onDismiss: @escaping () -> Void
    ) {
        self.mode = mode
        self.onDismiss = onDismiss
        _vm = State(initialValue: OnboardingViewModel(
            personaService: personaService,
            personaRepository: personaRepository,
            pendingJobStore: pendingJobStore
        ))
        _path = State(initialValue: mode == .recover ? [.generating] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            root
                .navigationDestination(for: CreateStep.self) { step in
                    destination(for: step)
                }
        }
        .environment(vm)
        .interactiveDismissDisabled()
    }

    @ViewBuilder
    private var root: some View {
        if mode == .recover {
            Theme.Ink.surface.ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
        } else {
            CreateWarningView(
                currentPersonaName: personaRepository.persona?.displayName ?? "your current persona",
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
                attachExistingJob: mode == .recover,
                onComplete: { path.append(.done) },
                onCancel: { cancel() }
            )
        case .done:
            DoneView(onSayHi: { finishSuccess() })
        }
    }

    /// The VM's success path already saved + hydrated the new persona. Now make
    /// it a fresh start: carry the consumed free-message count forward so a new
    /// persona never grants another free batch, then wipe the old thread,
    /// memories, and self-facts, mark the free create as consumed, and dismiss.
    private func finishSuccess() {
        let userCount = chat.messages.lazy.filter { $0.role == .user }.count
        UserDefaultsChatQuotaLedger().carry(userCount)
        chat.deleteAllLocalMessages()
        memories.resetForDelete()
        personaSelfFacts.resetForDelete()
        PersonaCreationLedger.markFreeCreateConsumed()
        onDismiss()
    }

    private func cancel() {
        vm.cancelActiveCreate()
        onDismiss()
    }
}
