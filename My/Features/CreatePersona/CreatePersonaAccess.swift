import Foundation

/// Outcome of the "Create your own" gating decision.
enum CreatePersonaAccess: Equatable {
    /// First custom create — always free, even for non-subscribers.
    case freeAllowed
    /// Free create already consumed, but the user is subscribed.
    case premiumAllowed
    /// Free create already consumed and not subscribed — show the paywall.
    case paywall
}

/// Pure gating policy for Flow B (create-your-own).
///
/// - `personasCreated`: the authoritative lifetime counter at
///   `users/{uid}.personasCreated` (bumped by `onboardCreatePersona`, *not* by
///   `selectPresetPersona`; survives data-delete). Read from Firestore.
/// - `didConsumeFreeCreateLocally`: a device-local fallback flag, set after a
///   successful create. Covers the offline / pre-read window and a server-read
///   failure without granting an extra free create.
/// - `isSubscribed`: current StoreKit entitlement.
///
/// The free create is granted only when *neither* signal says it's been used.
func resolveCreatePersonaAccess(
    personasCreated: Int,
    didConsumeFreeCreateLocally: Bool,
    isSubscribed: Bool
) -> CreatePersonaAccess {
    let hasConsumedFree = personasCreated >= 1 || didConsumeFreeCreateLocally
    if !hasConsumedFree { return .freeAllowed }
    return isSubscribed ? .premiumAllowed : .paywall
}
