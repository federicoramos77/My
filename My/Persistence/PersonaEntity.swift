import Foundation
import OSLog
import SwiftData

/// On-device persistence for the persona descriptor.
///
/// The persona lives **on the device** (this entity) and **on Firestore** at
/// `users/{uid}/persona/main` only as a server-side ledger of generated
/// assets (Storage paths, future voiceId, etc.) so they can be cleaned up
/// later. The Firestore copy is *not* read back into UI state — SwiftData is
/// the single source of truth for what the app shows.
///
/// Schema is intentionally CloudKit-ready: raw strings for enums, primitive
/// arrays only, no Firestore-specific types, no associated-value enums.
@Model
final class PersonaEntity {
    @Attribute(.unique) var id: String
    var displayName: String
    var relationshipRaw: String
    var age: Int?
    var genderRaw: String
    var personalityTraits: [String]
    var interests: [String]
    var textingStyleRaw: String
    var textingFrequencyRaw: String
    var appearancePrompt: String
    /// Optional free-text notes mirrored from the persona doc; `nil` for rows
    /// written before this field was introduced.
    var notes: String?
    /// Optional backstory encoded as JSON. `Data?` keeps the SwiftData
    /// schema simple and lets us evolve `PersonaBackstory` fields without a
    /// store migration; decoding is best-effort and silently drops malformed
    /// blobs (matches the original Firestore parser's behaviour).
    var backstoryData: Data?
    /// Internal identity blueprint stored only on the server. We keep the
    /// path so a future regenerate can prove we still own one without
    /// re-uploading, but never hold the bytes locally.
    var referenceStoragePath: String?
    /// Server URL is retained only as a download hint for the image
    /// hydrator. The bytes themselves live in `PersonaImageEntity`.
    var headshotStoragePath: String?
    var headshotURL: URL?
    var fullBodyStoragePath: String?
    var fullBodyURL: URL?
    var createdAt: Date
    var updatedAt: Date
    /// Mirrored from the Firestore persona doc; default `0` covers existing
    /// SwiftData rows written before this field was introduced.
    var regenerateCount: Int = 0
    /// IANA timezone resolved server-side; `nil` for personas created before
    /// this field landed (lazy-backfilled by the chat callable on first use).
    var timezone: String?

    @Relationship(deleteRule: .cascade, inverse: \PersonaImageEntity.persona)
    var images: [PersonaImageEntity] = []

    init(
        id: String,
        displayName: String,
        relationshipRaw: String,
        age: Int?,
        genderRaw: String,
        personalityTraits: [String],
        interests: [String],
        textingStyleRaw: String,
        textingFrequencyRaw: String,
        appearancePrompt: String,
        notes: String?,
        backstoryData: Data?,
        referenceStoragePath: String?,
        headshotStoragePath: String?,
        headshotURL: URL?,
        fullBodyStoragePath: String?,
        fullBodyURL: URL?,
        createdAt: Date,
        updatedAt: Date,
        regenerateCount: Int,
        timezone: String?
    ) {
        self.id = id
        self.displayName = displayName
        self.relationshipRaw = relationshipRaw
        self.age = age
        self.genderRaw = genderRaw
        self.personalityTraits = personalityTraits
        self.interests = interests
        self.textingStyleRaw = textingStyleRaw
        self.textingFrequencyRaw = textingFrequencyRaw
        self.appearancePrompt = appearancePrompt
        self.notes = notes
        self.backstoryData = backstoryData
        self.referenceStoragePath = referenceStoragePath
        self.headshotStoragePath = headshotStoragePath
        self.headshotURL = headshotURL
        self.fullBodyStoragePath = fullBodyStoragePath
        self.fullBodyURL = fullBodyURL
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.regenerateCount = regenerateCount
        self.timezone = timezone
    }
}

extension PersonaEntity {
    convenience init(from persona: Persona) {
        self.init(
            id: persona.id,
            displayName: "",
            relationshipRaw: "",
            age: nil,
            genderRaw: "",
            personalityTraits: [],
            interests: [],
            textingStyleRaw: "",
            textingFrequencyRaw: "",
            appearancePrompt: "",
            notes: nil,
            backstoryData: nil,
            referenceStoragePath: nil,
            headshotStoragePath: nil,
            headshotURL: nil,
            fullBodyStoragePath: nil,
            fullBodyURL: nil,
            createdAt: persona.createdAt,
            updatedAt: persona.updatedAt,
            regenerateCount: 0,
            timezone: nil
        )
        update(from: persona)
    }

    /// Updates everything except `id` and `createdAt` (immutable after insert).
    func update(from persona: Persona) {
        displayName = persona.displayName
        relationshipRaw = persona.relationship.rawValue
        age = persona.age
        genderRaw = persona.gender.rawValue
        personalityTraits = persona.personalityTraits
        interests = persona.interests
        textingStyleRaw = persona.textingStyle.rawValue
        textingFrequencyRaw = persona.textingFrequency.rawValue
        appearancePrompt = persona.appearancePrompt
        notes = persona.notes
        timezone = persona.timezone
        backstoryData = PersonaEntity.encode(persona.backstory)
        referenceStoragePath = persona.referenceStoragePath
        headshotStoragePath = persona.headshotStoragePath
        headshotURL = persona.headshotURL
        fullBodyStoragePath = persona.fullBodyStoragePath
        fullBodyURL = persona.fullBodyURL
        updatedAt = persona.updatedAt
        regenerateCount = persona.regenerateCount
    }

    func toPersona() -> Persona? {
        guard
            let relationship = Relationship(rawValue: relationshipRaw),
            let gender = Gender(rawValue: genderRaw),
            let textingStyle = TextingStyle(rawValue: textingStyleRaw),
            let textingFrequency = TextingFrequency(rawValue: textingFrequencyRaw)
        else {
            Log.persona.error("PersonaEntity has unknown enum raw values; dropping.")
            return nil
        }
        return Persona(
            id: id,
            displayName: displayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: personalityTraits,
            interests: interests,
            textingStyle: textingStyle,
            textingFrequency: textingFrequency,
            appearancePrompt: appearancePrompt,
            notes: notes,
            backstory: PersonaEntity.decode(backstoryData),
            referenceStoragePath: referenceStoragePath,
            referenceURL: nil,
            headshotStoragePath: headshotStoragePath,
            headshotURL: headshotURL,
            fullBodyStoragePath: fullBodyStoragePath,
            fullBodyURL: fullBodyURL,
            createdAt: createdAt,
            updatedAt: updatedAt,
            regenerateCount: regenerateCount,
            timezone: timezone
        )
    }

    private static func encode(_ backstory: PersonaBackstory?) -> Data? {
        guard let backstory else { return nil }
        return try? JSONEncoder().encode(backstory)
    }

    private static func decode(_ data: Data?) -> PersonaBackstory? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(PersonaBackstory.self, from: data)
    }
}

/// On-device storage for a persona's user-visible images. One row per kind
/// per persona. Bytes are JPEG-compressed at write time; the original
/// Storage URL is kept on `PersonaEntity` only as a download hint.
///
/// The reference sheet is intentionally not modelled here — it's the
/// server's identity blueprint and never displayed locally.
@Model
final class PersonaImageEntity {
    @Attribute(.unique) var id: String
    var personaId: String
    var kindRaw: String
    var data: Data
    var updatedAt: Date
    var persona: PersonaEntity?

    init(
        id: String,
        personaId: String,
        kindRaw: String,
        data: Data,
        updatedAt: Date,
        persona: PersonaEntity? = nil
    ) {
        self.id = id
        self.personaId = personaId
        self.kindRaw = kindRaw
        self.data = data
        self.updatedAt = updatedAt
        self.persona = persona
    }
}

enum PersonaImageKind: String, CaseIterable, Sendable {
    case headshot
    case fullbody

    /// Stable composite id so a regenerate of the same kind upserts cleanly.
    func storageId(personaId: String) -> String {
        "\(personaId)-\(rawValue)"
    }
}
