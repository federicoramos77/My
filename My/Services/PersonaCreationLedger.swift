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

    /// Device-local fallback signal that a free create was already used.
    static var didConsumeFreeCreate: Bool {
        UserDefaults.standard.bool(forKey: didConsumeFreeCreateKey)
    }

    /// Set once a Flow-B create succeeds. Idempotent.
    static func markFreeCreateConsumed() {
        UserDefaults.standard.set(true, forKey: didConsumeFreeCreateKey)
    }
}
