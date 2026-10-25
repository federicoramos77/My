import ActivityKit
import Foundation

/// Shared with the widget extension. Keep encoded attributes + state below 4 KB.
nonisolated struct PersonaCreationAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        var phase: Phase
        /// A bounded, tiny JPEG thumbnail travels with the state so it also
        /// renders when the app is suspended and the widget has no network.
        var headshotBase64: String? = nil
    }

    enum Phase: String, Codable, Hashable, Sendable {
        case generating, portraits, ready, failed, cancelled

        var isTerminal: Bool { self == .ready || self == .failed || self == .cancelled }
        var label: String {
            switch self {
            case .generating: "Creating your persona"
            case .portraits: "Finishing their photos"
            case .ready: "Ready to meet you"
            case .failed: "Creation needs attention"
            case .cancelled: "Creation cancelled"
            }
        }
        var symbol: String {
            switch self {
            case .generating, .portraits: "sparkles"
            case .ready: "checkmark"
            case .failed: "exclamationmark"
            case .cancelled: "xmark"
            }
        }
    }

    let requestID: String
    let personaName: String
    let startedAt: Date
    /// Snapshot the chosen vibe so remote updates retain it without shared defaults.
    var hue: Double? = nil
}
