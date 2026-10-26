import Foundation

enum Relationship: String, Codable, CaseIterable, Sendable, Identifiable {
    case friend, partner, mentor, sibling
    var id: String { rawValue }

    var label: String {
        switch self {
        case .friend: "Friend"
        case .partner: "Partner"
        case .mentor: "Mentor"
        case .sibling: "Sibling"
        }
    }
}

enum Gender: String, Codable, CaseIterable, Sendable, Identifiable {
    case woman, man, nonbinary
    var id: String { rawValue }

    var subjectPronoun: String {
        switch self {
        case .woman: "she"
        case .man: "he"
        case .nonbinary: "they"
        }
    }

    var objectPronoun: String {
        switch self {
        case .woman: "her"
        case .man: "him"
        case .nonbinary: "them"
        }
    }

    var possessivePronoun: String {
        switch self {
        case .woman: "her"
        case .man: "his"
        case .nonbinary: "their"
        }
    }

    var questionWithBe: String { "\(self == .nonbinary ? "are" : "is") \(subjectPronoun)" }
    var questionAuxiliary: String { self == .nonbinary ? "do" : "does" }

    func verb(_ base: String, singular: String) -> String {
        self == .nonbinary ? base : singular
    }

    var label: String {
        switch self {
        case .woman: "Woman"
        case .man: "Man"
        case .nonbinary: "Non-binary"
        }
    }
}

enum TextingStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case casual, formal, warm, playful, dry
    var id: String { rawValue }

    var label: String {
        switch self {
        case .casual: "Casual"
        case .formal: "Formal"
        case .warm: "Warm"
        case .playful: "Playful"
        case .dry: "Dry"
        }
    }
}

enum AgeGroup: String, Codable, CaseIterable, Sendable, Identifiable {
    case under18, range18to29, range30to44, range45to64, range65plus
    var id: String { rawValue }

    var label: String {
        switch self {
        case .under18: "Under 18"
        case .range18to29: "18 - 29 years"
        case .range30to44: "30 - 44 years"
        case .range45to64: "45 - 64 years"
        case .range65plus: "65 and above"
        }
    }

    var isAdult: Bool { self != .under18 }

    /// Mid-range default seeded into the persona's age field. Nil for under-18
    /// because that group never lands in onboarding.
    var representativeAge: Int? {
        switch self {
        case .under18: nil
        case .range18to29: 24
        case .range30to44: 37
        case .range45to64: 55
        case .range65plus: 70
        }
    }
}

enum TextingFrequency: String, Codable, CaseIterable, Sendable, Identifiable {
    case low, medium, high
    var id: String { rawValue }

    var label: String {
        switch self {
        case .low: "Rarely"
        case .medium: "Sometimes"
        case .high: "A lot"
        }
    }

    var hint: String {
        switch self {
        case .low: "Texts a few times a week"
        case .medium: "Texts most days"
        case .high: "Texts throughout the day"
        }
    }
}
