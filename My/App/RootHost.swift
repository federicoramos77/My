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
                if let seed = pendingCreateSeed {
                    OnboardingFlow(
                        personaService: personaService,
                        personaRepository: persona,
                        pendingJobStore: pendingJobStore,
                        seedInput: seed
                    )
                } else {
                    FirstRunFlow(
                        personaService: personaService,
                        personaRepository: persona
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
        .task(id: persona.hasLoaded) {
            guard persona.hasLoaded, !didCheckPending else { return }
            didCheckPending = true
            if persona.persona == nil,
               let pending = try? pendingJobStore.current(),
               pending.kind == .create,
               let snapshot = pending.inputSnapshot {
                pendingCreateSeed = snapshot
            }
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
