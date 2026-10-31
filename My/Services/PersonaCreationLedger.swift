import Foundation
import PersonalFirebase

/// Reads the lifetime `personasCreated` counter and owns the local
/// "free create consumed" fallback flag used by `resolveCreatePersonaAccess`.
enum PersonaCreationLedger {
    static let didConsumeFreeCreateKey = "createPersona.didConsumeFreeCreate.v1"

    /// Authoritative lifetime count from `users/{uid}`. Absent field → 0.
    static func personasCreated(uid: String) async throws -> Int {
        let snapshot = try await Firestore.firestore()
            .document("users/\(uid)")
            .getDocument(source: .server)
        return FirestoreCoercion.int(snapshot.data()?["personasCreated"]) ?? 0
    }

    /// Bounded, non-throwing read used by the gating UI. Returns `nil` when the
    /// count can't be obtained within `timeout` — covering not just a thrown
    /// error but a *stalled* read that never returns. Callers block new creation until the count can be checked; a local
    /// consumed flag can still deny access immediately. A stalled network
    /// never pins the button in its checking state.
    static func personasCreated(uid: String, timeout: Duration) async -> Int? {
        await withTimeoutOrNil(timeout) {
            try await personasCreated(uid: uid)
        }
    }

    /// Device-local fallback signal that a free create was already used.
    static var didConsumeFreeCreate: Bool {
        UserDefaults.standard.bool(forKey: didConsumeFreeCreateKey)
    }

    /// Set as soon as any custom creation succeeds (including recovery). Idempotent.
    static func markFreeCreateConsumed() {
        UserDefaults.standard.set(true, forKey: didConsumeFreeCreateKey)
    }
}
