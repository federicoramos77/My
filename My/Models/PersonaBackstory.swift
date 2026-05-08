import Foundation

/// The persona's generated past life: birthday, hometown, family, job,
/// formative moments, quirks. Set once during onboarding by the
/// `onboardCreatePersona` callable, persisted on the Firestore persona doc,
/// and folded into every chat turn's system prompt.
///
/// Field names match the wire format 1:1 so the same struct serializes both
/// into Firestore (via `PersonaRepository`) and into the chat callable (via
/// `PersonaContextDTO`). `birthday` stays a string (ISO 8601 "YYYY-MM-DD")
/// end-to-end — the persona only quotes it conversationally, no date math
/// is needed at the model layer.
struct PersonaBackstory: Codable, Equatable, Sendable {
    var birthday: String
    var birthplace: String
    var currentCity: String
    var family: String
    var education: String
    var career: String
    var formativeMoments: [String]
    var quirks: [String]
}
