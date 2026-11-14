import Foundation

struct ModerationAlert: Identifiable, Equatable {
    let id = UUID()
    let messageId: String
    let originalText: String
    let categories: [String]

    var displayMessage: String {
        "This message can't be sent because it appears to violate our content policy."
            + (categories.isEmpty ? "" : " (\(categories.joined(separator: ", ")))")
            + " Please edit it and try again."
    }
}

struct TurnPills: Equatable {
    let messageId: String
    let texts: [String]
}
