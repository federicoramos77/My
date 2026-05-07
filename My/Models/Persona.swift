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
    var referenceStoragePath: String?       // Firebase Storage path of the persona reference image
    var referenceURL: URL?                  // Long-lived signed URL the app downloads + caches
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
        createdAt: .now,
        updatedAt: .now
    )
}
