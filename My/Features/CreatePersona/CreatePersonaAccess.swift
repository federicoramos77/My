import Foundation

enum CreatePersonaAccess: Equatable {
    case allowed
    case alreadyCreated
    case unavailable
}

/// A successful custom creation uses the lifetime allowance, regardless of
/// subscription. An unknown server count must never grant another creation.
func resolveCreatePersonaAccess(
    personasCreated: Int?,
    didConsumeFreeCreateLocally: Bool
) -> CreatePersonaAccess {
    if didConsumeFreeCreateLocally || (personasCreated ?? 0) >= 1 {
        return .alreadyCreated
    }
    guard personasCreated != nil else { return .unavailable }
    return .allowed
}
