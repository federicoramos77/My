import Foundation

/// One curated preset persona, as shown in the first-run picker grid and the
/// "Meet [name]" detail screen. This is a *presentation* model: it carries
/// only the fields the picker UI needs. The full descriptor (backstory,
/// wardrobe, prompts) lives server-side in `presetPersonas/{id}` and is applied
/// to `persona/main` by the `selectPresetPersona` callable — the client never
/// needs it for display.
///
/// Two decode paths: `init?(presetId:data:)` from a Firestore document
/// dictionary, and `Codable` for the on-device cache.
struct PresetPersona: Identifiable, Equatable, Hashable, Sendable, Codable {
    var id: String { presetId }

    let presetId: String
    let order: Int
    let gridTagline: String
    let displayName: String
    let relationship: Relationship
    let age: Int
    let gender: Gender
    let personalityTraits: [String]
    let interests: [String]
    let headshotURL: URL?
    let fullBodyURL: URL?

    init(
        presetId: String,
        order: Int,
        gridTagline: String,
        displayName: String,
        relationship: Relationship,
        age: Int,
        gender: Gender,
        personalityTraits: [String],
        interests: [String],
        headshotURL: URL?,
        fullBodyURL: URL?
    ) {
        self.presetId = presetId
        self.order = order
        self.gridTagline = gridTagline
        self.displayName = displayName
        self.relationship = relationship
        self.age = age
        self.gender = gender
        self.personalityTraits = personalityTraits
        self.interests = interests
        self.headshotURL = headshotURL
        self.fullBodyURL = fullBodyURL
    }

    /// Decode from a Firestore document's `data()` dictionary. Returns `nil`
    /// if a required field is missing or malformed, so a single bad catalog
    /// doc can be skipped rather than dead-ending the grid.
    init?(presetId: String, data: [String: Any]) {
        guard
            let order = data["order"] as? Int,
            let gridTagline = data["gridTagline"] as? String,
            let displayName = data["displayName"] as? String,
            let relationshipRaw = data["relationship"] as? String,
            let relationship = Relationship(rawValue: relationshipRaw),
            let age = data["age"] as? Int,
            let genderRaw = data["gender"] as? String,
            let gender = Gender(rawValue: genderRaw)
        else { return nil }

        self.presetId = presetId
        self.order = order
        self.gridTagline = gridTagline
        self.displayName = displayName
        self.relationship = relationship
        self.age = age
        self.gender = gender
        self.personalityTraits = (data["personalityTraits"] as? [String]) ?? []
        self.interests = (data["interests"] as? [String]) ?? []
        self.headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:))
        self.fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:))
    }
}
