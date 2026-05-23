import Foundation

/// Wire shapes for the proactive callables. Mirror of the cloud function
/// contracts in `cloud-functions-my/functions/src/proactive/types.ts`. Keep
/// names + types in sync. These travel only at call time and are never
/// persisted on either side.

// MARK: - Context bundle

nonisolated struct ProactiveContextBundle: Codable, Sendable {
    let history: [ChatHistoryItem]
    let memories: [String]
    /// Persona's own invented self-facts (anecdotes, preferences, etc.).
    /// Wire-only and never persisted server-side. Sent as an empty array
    /// when there are none; server tolerates both `[]` and missing.
    let personaSelfFacts: [String]
    let persona: PersonaContextDTO
    let localNow: LocalNow

    nonisolated struct ChatHistoryItem: Codable, Sendable {
        let role: String
        let text: String
    }

    nonisolated struct LocalNow: Codable, Sendable {
        let iso: String
        let hour: Int
    }
}

/// Slim persona projection used in proactive calls. Mirrors the chat
/// `PersonaContextDTO` deliberately — `appearancePrompt` and reference
/// images aren't fed to chat-style models, so they don't belong here.
nonisolated struct PersonaContextDTO: Codable, Sendable {
    let displayName: String
    let relationship: String
    let age: Int?
    let gender: String
    let personalityTraits: [String]
    let interests: [String]
    let notes: String?
    let textingStyle: String
    let textingFrequency: String
    /// Optional: only personas onboarded after the backstory feature shipped
    /// have one. Sent through unchanged so the server can fold it into the
    /// system prompt.
    let backstory: PersonaBackstory?

    init(_ persona: Persona) {
        self.displayName = persona.displayName
        self.relationship = persona.relationship.rawValue
        self.age = persona.age
        self.gender = persona.gender.rawValue
        self.personalityTraits = persona.personalityTraits
        self.interests = persona.interests
        self.notes = persona.notes
        self.textingStyle = persona.textingStyle.rawValue
        self.textingFrequency = persona.textingFrequency.rawValue
        self.backstory = persona.backstory
    }
}

// MARK: - Bubble + inline image (shared shapes)

nonisolated struct ProactiveBubble: Codable, Sendable, Hashable {
    let id: String
    let text: String
    let displayDelayMs: Int
}

/// Inline photo payload attached to a proactive response by the cron's
/// follow-up pass. Bytes ride inside the Firestore doc rather than via
/// Storage — chat-time images live only on-device per the privacy posture,
/// and the response doc is deleted by the listener after pickup.
nonisolated struct ProactiveImage: Sendable, Hashable {
    /// Decoded JPEG/WebP bytes ready to hand to `ChatMessage(imageData:)`.
    let data: Data
    let mimeType: String
    let caption: String?
}

// MARK: - setUserTimeZone

nonisolated struct SetUserTimeZoneRequest: Codable, Sendable {
    let timeZone: String
}

nonisolated struct SetUserTimeZoneResponse: Codable, Sendable {
    let ok: Bool
}

// MARK: - setProactiveContext

/// Server response for the `setProactiveContext` callable. Request shape
/// is `ProactiveContextBundle` sent directly (no wrapping).
nonisolated struct SetProactiveContextResponse: Codable, Sendable {
    let ok: Bool
}
