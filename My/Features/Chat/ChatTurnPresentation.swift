import Foundation

struct ModerationAlert: Identifiable, Equatable {
    let id = UUID()
    let messageId: String
    let originalText: String
    let categories: [String]

    var displayMessage: String {
        guard !categories.isEmpty else {
            return String(localized: "This message can't be sent because it appears to violate our content policy. Please edit it and try again.")
        }
        let list = categories.joined(separator: ", ")
        return String(localized: "This message can't be sent because it appears to violate our content policy. (\(list)) Please edit it and try again.")
    }
}

struct TurnPills: Equatable {
    let messageId: String
    let texts: [String]
}
