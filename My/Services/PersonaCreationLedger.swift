import Foundation
import PersonalFirebase

/// Reads the lifetime `personasCreated` counter and owns the local
/// "free create consumed" fallback flag used by `resolveCreatePersonaAccess`.
enum PersonaCreationLedger {
    private static let didConsumeFreeCreateKey = "createPersona.didConsumeFreeCreate.v1"

    /// Authoritative lifetime count from `users/{uid}`. Absent field → 0.
    static func personasCreated(uid: String) async throws -> Int {
        let snapshot = try await Firestore.firestore()
            .document("users/\(uid)")
            .getDocument()
        return FirestoreCoercion.int(snapshot.data()?["personasCreated"]) ?? 0
    }

    /// Bounded, non-throwing read used by the gating UI. Returns `nil` when the
    /// count can't be obtained within `timeout` — covering not just a thrown
    /// error but a *stalled* read that never returns. Callers fall back to the
    /// local `didConsumeFreeCreate` signal, so a slow or limbo network can
    /// never pin the "Create your own" button in its checking state.
    static func personasCreated(uid: String, timeout: Duration) async -> Int? {
        await withTimeoutOrNil(timeout) {
            try await personasCreated(uid: uid)
        }
    }

    /// Device-local fallback signal that a free create was already used.
    static var didConsumeFreeCreate: Bool {
        UserDefaults.standard.bool(forKey: didConsumeFreeCreateKey)
    }

    /// Set once a Flow-B create succeeds. Idempotent.
    static func markFreeCreateConsumed() {
        UserDefaults.standard.set(true, forKey: didConsumeFreeCreateKey)
    }
}
