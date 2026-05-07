import Foundation

struct Persona: Codable, Equatable, Sendable, Identifiable {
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
