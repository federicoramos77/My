import Foundation

/// The persona's generated past life: birthday, hometown, structured family,
/// education, career, named close friends, formative moments, quirks. Set
/// once during onboarding by the `onboardCreatePersona` callable, persisted
/// on the Firestore persona doc, and folded into every chat turn's system
/// prompt.
///
/// Field names match the wire format 1:1 so the same struct serializes both
/// into Firestore (via `PersonaRepository`) and into the chat callable (via
/// `PersonaContextDTO`). `birthday` stays a string (ISO 8601 "YYYY-MM-DD")
/// end-to-end — the persona only quotes it conversationally, no date math
/// is needed at the model layer.
///
/// `family` was a free-text string in the original schema. The chat LLM
/// would happily leave it vague ("she has a close family") and then refuse
/// to invent specifics on the spot. The structured shape forces the
/// generator to commit to real names so the persona can answer
/// "what's your mom's name?" without breaking character. Old persona docs
/// with `family: String` are upgraded server-side on the next chat call;
/// the decoder here also accepts both shapes so a stale local payload
/// round-trips safely.
nonisolated struct PersonaBackstory: Codable, Equatable, Sendable {
    var birthday: String
    var birthplace: String
    var currentCity: String
    var family: PersonaFamily
    var education: String
    var career: String
    var closeFriends: [PersonaCloseFriend]
    var currentRelationshipStatus: String
    var formativeMoments: [String]
    var quirks: [String]

    init(
        birthday: String,
        birthplace: String,
        currentCity: String,
        family: PersonaFamily,
        education: String,
        career: String,
        closeFriends: [PersonaCloseFriend],
        currentRelationshipStatus: String,
        formativeMoments: [String],
        quirks: [String]
    ) {
        self.birthday = birthday
        self.birthplace = birthplace
        self.currentCity = currentCity
        self.family = family
        self.education = education
        self.career = career
        self.closeFriends = closeFriends
        self.currentRelationshipStatus = currentRelationshipStatus
        self.formativeMoments = formativeMoments
        self.quirks = quirks
    }

    private enum CodingKeys: String, CodingKey {
        case birthday
        case birthplace
        case currentCity
        case family
        case education
        case career
        case closeFriends
        case currentRelationshipStatus
        case formativeMoments
        case quirks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        birthday = try container.decodeIfPresent(String.self, forKey: .birthday) ?? ""
        birthplace = try container.decodeIfPresent(String.self, forKey: .birthplace) ?? ""
        currentCity = try container.decodeIfPresent(String.self, forKey: .currentCity) ?? ""
        education = try container.decodeIfPresent(String.self, forKey: .education) ?? ""
        career = try container.decodeIfPresent(String.self, forKey: .career) ?? ""
        currentRelationshipStatus = try container.decodeIfPresent(String.self, forKey: .currentRelationshipStatus) ?? ""
        formativeMoments = try container.decodeIfPresent([String].self, forKey: .formativeMoments) ?? []
        quirks = try container.decodeIfPresent([String].self, forKey: .quirks) ?? []
        closeFriends = try container.decodeIfPresent([PersonaCloseFriend].self, forKey: .closeFriends) ?? []
        if let structured = try? container.decode(PersonaFamily.self, forKey: .family) {
            family = structured
        } else if let legacy = try? container.decode(String.self, forKey: .family) {
            family = PersonaFamily.legacyPlaceholder(rawSummary: legacy)
        } else {
            family = PersonaFamily.empty
        }
    }
}

/// One named parent. `alive` and `occupation` exist so the persona can
/// answer routine "what does your mom do?" / "is your dad still around?"
/// follow-ups without inventing fresh-and-inconsistent details. The model
/// is instructed to emit a non-empty `name`; an empty string only appears
/// when we synthesize a placeholder for a legacy `family: String` doc.
nonisolated struct PersonaParent: Codable, Equatable, Sendable {
    var name: String
    var alive: Bool
    var occupation: String
    var relationship: String
}

nonisolated struct PersonaSibling: Codable, Equatable, Sendable {
    var name: String
    var age: Int
    var relationship: String
}

nonisolated struct PersonaCloseFriend: Codable, Equatable, Sendable {
    var name: String
    var howMet: String
}

nonisolated struct PersonaFamily: Codable, Equatable, Sendable {
    var mother: PersonaParent
    var father: PersonaParent
    var siblings: [PersonaSibling]
    var extended: String

    static let empty = PersonaFamily(
        mother: PersonaParent(name: "", alive: true, occupation: "", relationship: ""),
        father: PersonaParent(name: "", alive: true, occupation: "", relationship: ""),
        siblings: [],
        extended: ""
    )

    /// Synthesised when an old-shape persona doc is decoded locally. The
    /// server's chat callable does the same thing so the next remote read
    /// will replace this with a real structured object — this just keeps
    /// the app alive in the meantime.
    static func legacyPlaceholder(rawSummary: String) -> PersonaFamily {
        PersonaFamily(
            mother: PersonaParent(name: "", alive: true, occupation: "", relationship: ""),
            father: PersonaParent(name: "", alive: true, occupation: "", relationship: ""),
            siblings: [],
            extended: rawSummary
        )
    }
}
