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

    static let preview = Persona(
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
        updatedAt: .now
    )
}
