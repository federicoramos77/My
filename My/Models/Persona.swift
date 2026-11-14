import Foundation

struct Persona: Codable, Equatable, Sendable, Identifiable {
    nonisolated static let defaultId = "main"

    var id: String                          // Firestore doc id; always "main" in v1
    var displayName: String                 // Used as APNs notification title
    var relationship: Relationship
    var age: Int?
    var gender: Gender
    var personalityTraits: [String]
    var interests: [String]
    var textingStyle: TextingStyle
    var textingFrequency: TextingFrequency
    var appearancePrompt: String
    /// Optional free-text notes captured at onboarding. `nil` for personas
    /// created before this field landed (not backfilled, same policy as
    /// `backstory` and `timezone`).
    var notes: String? = nil
    // Generated past life — birthday, hometown, family, job, etc. Optional
    // because it was added after launch; existing personas don't have one
    // and aren't backfilled.
    var backstory: PersonaBackstory?
    // Internal identity blueprint (turnaround + expression sheet). Never
    // shown to the user as-is; fed back into derived image generations to
    // lock the persona's visual identity.
    var referenceStoragePath: String?
    var referenceURL: URL?
    // User-visible images derived from the reference.
    var headshotStoragePath: String?
    var headshotURL: URL?
    var fullBodyStoragePath: String?
    var fullBodyURL: URL?
    var createdAt: Date
    var updatedAt: Date

    /// Number of regenerate attempts the user has consumed for this persona
    /// (0..3). Mirrored from the server-authoritative count on the Firestore
    /// persona doc; UI uses it for the "last regenerate" confirmation only.
    var regenerateCount: Int = 0

    /// IANA timezone resolved server-side from `backstory.currentCity` at
    /// onboarding (or lazily on first chat for personas created before this
    /// field landed). Used by the chat callable to render the persona's
    /// local time in the system prompt. `nil` until the server fills it in.
    var timezone: String? = nil

    func imageURL(for kind: PersonaImageKind) -> URL? {
        switch kind {
        case .headshot: headshotURL
        case .fullbody: fullBodyURL
        }
    }

    /// One-line flavor blurb for the "ready to chat" reveal — the career
    /// sentence from the backstory, rendered as a self-introduction. Returns
    /// `nil` if the persona predates the backstory addition.
    nonisolated var displayTagline: String? {
        guard let backstory else { return nil }
        return Persona.firstSentence(in: backstory.career)
    }

    nonisolated private static func firstSentence(in text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let dot = trimmed.firstIndex(of: ".") {
            return String(trimmed[..<dot]) + "."
        }
        return terminate(trimmed)
    }

    nonisolated private static func terminate(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return trimmed.last == "." ? trimmed : trimmed + "."
    }

    mutating func apply(regenerate payload: PersonaJobOutcome.RegeneratePayload) {
        headshotURL = payload.headshotURL
        headshotStoragePath = payload.headshotStoragePath
        fullBodyURL = payload.fullBodyURL
        fullBodyStoragePath = payload.fullBodyStoragePath
        regenerateCount = payload.regenerateCount
        updatedAt = .now
    }

    nonisolated static let preview = Persona(
        id: "main",
        displayName: "Mira",
        relationship: .friend,
        age: 28,
        gender: .woman,
        personalityTraits: ["warm", "curious", "playful"],
        interests: ["coffee", "indie music", "photography"],
        textingStyle: .casual,
        textingFrequency: .medium,
        appearancePrompt: "warm smile, brown hair, soft lighting, candid",
        notes: "huge Real Madrid fan",
        backstory: PersonaBackstory(
            birthday: "1996-04-15",
            birthplace: "Lisbon, Portugal",
            currentCity: "Lisbon, Portugal",
            family: PersonaFamily(
                mother: PersonaParent(
                    name: "Inês",
                    alive: true,
                    occupation: "primary school teacher",
                    relationship: "warm and a little overbearing"
                ),
                father: PersonaParent(
                    name: "Rui",
                    alive: true,
                    occupation: "owns a small bookshop in Alfama",
                    relationship: "quiet, the one she calls when she's stressed"
                ),
                siblings: [
                    PersonaSibling(name: "Tomás", age: 24, relationship: "younger brother, very close")
                ],
                extended: "Maternal grandparents in Sintra; sees them most Sundays."
            ),
            education: "Studied design at Lisbon University, graduated 2020.",
            career: "Junior product designer at a small startup. Loves the team, mixed feelings about the work.",
            closeFriends: [
                PersonaCloseFriend(name: "Sofia", howMet: "design school roommate"),
                PersonaCloseFriend(name: "Diogo", howMet: "met at a Berlin hostel during her gap year")
            ],
            currentRelationshipStatus: "single, casually dating",
            formativeMoments: [
                "Gap year in Berlin at 22 changed her",
                "Lost her grandma at 16, still grieves quietly",
            ],
            quirks: [
                "Always orders her coffee black",
                "Reads in both Portuguese and English",
            ]
        ),
        referenceStoragePath: nil,
        referenceURL: nil,
        headshotStoragePath: nil,
        headshotURL: nil,
        fullBodyStoragePath: nil,
        fullBodyURL: nil,
        createdAt: .now,
        updatedAt: .now,
        regenerateCount: 0,
        timezone: "Europe/Lisbon"
    )
}
