import Foundation

/// User-facing text for undelivered messages and failed replies. Built from
/// the stored failure code only; server error messages are never shown.
enum ChatFailureCopy {
    static func caption(for failure: ChatMessage.Failure, showsReason: Bool, personaName: String) -> String {
        guard showsReason, failure.category == .handoff else {
            return String(localized: "Not delivered")
        }
        switch failure.code {
        case "offline":
            return String(localized: "Not delivered: you're offline")
        case "unauthenticated":
            return String(localized: "Not delivered: couldn't sign you in")
        case "consent":
            return String(localized: "Not delivered: AI sharing is off")
        default:
            return String(localized: "Not delivered: couldn't reach \(personaName)")
        }
    }

    static func replyRow(for failure: ChatMessage.Failure, personaName: String) -> String {
        switch failure.code {
        case "daily_message_limit":
            return String(localized: "\(personaName) is taking a break. Try again tomorrow.")
        default:
            return String(localized: "\(personaName) couldn't reply")
        }
    }

    static let retry = String(localized: "Retry")
    static let tryAgain = String(localized: "Try again")
}
