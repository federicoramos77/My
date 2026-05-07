import Foundation

@Observable
final class AppRouter {
    enum Route: Equatable { case loading, onboarding, chat }

    var pendingMessageId: String?

    static func resolve(
        authState: AuthService.State,
        personaLoaded: Bool,
        onboardingCompleted: Bool
    ) -> Route {
        switch authState {
        case .signingIn:
            return .loading
        case .signedIn:
            guard personaLoaded else { return .loading }
            return onboardingCompleted ? .chat : .onboarding
        }
    }
}
