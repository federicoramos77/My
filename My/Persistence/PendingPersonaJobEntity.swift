import Foundation
import SwiftData

/// Local-only signal that a persona job (create or regenerate) was started
/// in this install. Persists across app kills so we can re-attach the
/// Firestore listener on cold launch instead of routing the user to
/// onboarding-from-scratch and orphaning the in-flight server-side work.
///
/// Single-row store — there's only ever one in-flight job per device. The
/// row is evicted on success, terminal failure, or user-initiated reset.
@Model
final class PendingPersonaJobEntity {
    @Attribute(.unique) var id: String
    var kindRaw: String
    /// JSON-encoded `PersonaInput.Snapshot`. Present only when `kindRaw ==
    /// "create"` — used to seed the OnboardingViewModel on cold launch so
    /// `GeneratingView` can render the right name and a retry has the data.
    var inputSnapshotData: Data?
    var requestID: String?
    var startedAt: Date

    init(
        id: String = "main",
        kindRaw: String,
        inputSnapshotData: Data?,
        startedAt: Date
    ) {
        self.id = id
        self.kindRaw = kindRaw
        self.inputSnapshotData = inputSnapshotData
        self.startedAt = startedAt
    }
}

enum PersonaJobKind: String, Sendable {
    case create
    case regenerateImages
}
