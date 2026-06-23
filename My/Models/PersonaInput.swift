import Foundation

@Observable
final class PersonaInput {
    var ageGroup: AgeGroup?
    var displayName: String = ""
    var relationship: Relationship = .friend
    var age: Int = 28
    var gender: Gender = .woman
    var personalityTraits: Set<String> = []
    var interests: Set<String> = []
    var textingStyle: TextingStyle = .casual
    var textingFrequency: TextingFrequency = .medium
    var appearancePrompt: String = ""
    var notes: String = ""

    var trimmedDisplayName: String {
        displayName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedAppearance: String {
        appearancePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var trimmedNotes: String {
        notes.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isValid: Bool {
        // Block only an explicit under-18 declaration. A `nil` age group is
        // fine: the create-your-own flow has no age-gate step (the user was
        // already age-verified during onboarding), so adulthood there rests on
        // `age >= 18`. Requiring a non-nil adult group would leave that flow's
        // confirm button permanently disabled.
        ageGroup != .under18
            && !trimmedDisplayName.isEmpty
            && age >= 18
            && (2...6).contains(personalityTraits.count)
            && (1...8).contains(interests.count)
            && trimmedAppearance.count >= 12
    }

    var snapshot: Snapshot {
        Snapshot(
            displayName: trimmedDisplayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: personalityTraits,
            interests: interests,
            textingStyle: textingStyle,
            textingFrequency: textingFrequency,
            appearancePrompt: trimmedAppearance,
            notes: trimmedNotes
        )
    }

    struct Snapshot: Sendable, Equatable, Codable {
        let displayName: String
        let relationship: Relationship
        let age: Int
        let gender: Gender
        let personalityTraits: Set<String>
        let interests: Set<String>
        let textingStyle: TextingStyle
        let textingFrequency: TextingFrequency
        let appearancePrompt: String
        let notes: String
    }
}

enum PersonaCatalog {
    static let personalityTraits: [String] = [
        "warm", "witty", "playful", "curious", "calm", "loyal",
        "ambitious", "gentle", "adventurous", "thoughtful", "sarcastic",
        "empathetic", "confident", "romantic", "intellectual",
        "creative", "supportive", "mysterious"
    ]

    static let interests: [String] = [
        "coffee", "music", "photography", "reading", "hiking",
        "cooking", "gaming", "travel", "art", "fitness", "movies",
        "technology", "nature", "design", "fashion", "science",
        "philosophy", "writing", "dance", "food", "sports"
    ]
}
