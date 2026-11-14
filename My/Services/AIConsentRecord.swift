import Foundation

struct AIConsentRecord: Codable, Equatable, Sendable {
    enum Choice: String, Codable, Sendable {
        case granted, declined, withdrawn
    }

    // Bump when providers, shared data, or purposes materially change.
    static let currentVersion = "2026-10-31.1"
    let version: String
    let choice: Choice
    let updatedAt: Date
}
