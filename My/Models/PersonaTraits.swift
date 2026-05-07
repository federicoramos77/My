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
