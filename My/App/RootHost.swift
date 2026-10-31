import SwiftUI
import UIKit

struct RootHost: View {
    let personaService: PersonaService
    let pendingJobStore: PendingPersonaJobStore

    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var persona
    @Environment(ChatRepository.self) private var chat
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFacts
    @Environment(ModerationService.self) private var moderation

    @State private var pendingCreateSeed: PersonaInput.Snapshot?
    @State private var didCheckPending = false

    var body: some View {
        let route = AppRouter.resolve(
            authState: auth.state,
            personaLoaded: persona.hasLoaded,
            onboardingCompleted: persona.onboardingCompleted
        )
        Group {
            switch route {
            case .loading:
                LoadingView()
            case .onboarding:
                if !didCheckPending {
                    LoadingView()
                } else {
                    FirstRunFlow(
                        personaService: personaService,
                        personaRepository: persona,
                        pendingJobStore: pendingJobStore,
                        recoveringCreate: pendingCreateSeed != nil
                    )
                }
            case .chat:
                ChatView(
                    chat: chat,
                    persona: persona,
                    auth: auth,
                    memories: memories,
                    personaSelfFacts: personaSelfFacts,
                    moderation: moderation
                )
            }
        }
        .animation(.smooth(duration: 0.35), value: route)
        .onChange(of: persona.onboardingCompleted) { _, completed in
            // A later data deletion must start at the picker, not revive the
            // recovery seed captured during this app launch.
            if completed { pendingCreateSeed = nil }
        }
        .task(id: persona.hasLoaded) {
            guard persona.hasLoaded, !didCheckPending else { return }
            didCheckPending = true
            if persona.persona == nil,
               let pending = try? pendingJobStore.current(),
               pending.kind == .create,
               let snapshot = pending.inputSnapshot {
                pendingCreateSeed = snapshot
            }
            await PersonaCreationActivity.shared.reconcile(pendingRequestID: (try? pendingJobStore.current())?.requestID)
        }
    }
}

private struct LoadingView: View {
    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            ProgressView()
                .tint(Theme.Ink.textPrimary)
        }
    }
}

#if DEBUG
#Preview("First launch") {
    let container = PreviewSupport.makeContainer()
    let persona = PreviewSupport.personaRepo(container: container, persona: nil)
    let memories = PreviewSupport.memoryRepo(container: container)
    let selfFacts = PreviewSupport.personaSelfFactRepo(container: container)
    let chat = PreviewSupport.chatRepo(container: container, memories: memories, personaSelfFacts: selfFacts)
    let pending = PendingPersonaJobStore(container: container)
    return RootHost(personaService: PersonaService(backend: MockPersonaBackend()), pendingJobStore: pending)
        .environment(AuthService.preview())
        .environment(persona)
        .environment(chat)
        .environment(memories)
        .environment(selfFacts)
        .environment(ModerationService())
        .environment(Palette())
        .environment(FeatureFlags())
        .environment(PresetPersonaRepository { PresetPersona.bundledFallback })
        .environment(StoreKitService())
        .preferredColorScheme(.dark)
}
#endif
