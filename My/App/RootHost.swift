import SwiftUI
import UIKit

struct RootHost: View {
    let personaService: PersonaService

    @Environment(AuthService.self) private var auth
    @Environment(PersonaRepository.self) private var persona
    @Environment(ChatRepository.self) private var chat
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFacts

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
                OnboardingFlow(personaService: personaService, personaRepository: persona)
            case .chat:
                ChatView(
                    chat: chat,
                    persona: persona,
                    auth: auth,
                    memories: memories,
                    personaSelfFacts: personaSelfFacts
                )
            }
        }
        .animation(.smooth(duration: 0.35), value: route)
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
