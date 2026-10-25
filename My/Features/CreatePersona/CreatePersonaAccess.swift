import Foundation

enum CreatePersonaAccess: Equatable {
    case allowed
    case alreadyCreated
    case unavailable
}

/// Free users get one successful creation across onboarding and Settings.
/// Subscribers can create more; the backend enforces their monthly allowance.
func resolveCreatePersonaAccess(
    personasCreated: Int?,
    didConsumeFreeCreateLocally: Bool,
    isSubscribed: Bool = false
) -> CreatePersonaAccess {
    if isSubscribed { return .allowed }
    if didConsumeFreeCreateLocally || (personasCreated ?? 0) >= 1 {
        return .alreadyCreated
    }
    guard personasCreated != nil else { return .unavailable }
    return .allowed
}
