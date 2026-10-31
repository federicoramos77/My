import Foundation

protocol PersonaBackend: Sendable {
    /// Creates the persona server-side: validates input, generates the
    /// reference sheet via `openai/gpt-image-2`, derives headshot + full
    /// body from it, uploads all three to Storage, writes the persona doc,
    /// and returns a Persona ready to render.
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String, requestID: String) async throws -> Persona

    func cancelPersonaCreation(uid: String, requestID: String) async throws -> Bool

    /// Regenerates the user-visible images (headshot + full body) using
    /// the existing reference as the identity anchor. The reference itself
    /// is preserved so the persona's underlying identity stays stable.
    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona

    /// Copies a server-side preset persona descriptor onto the user's
    /// `persona/main` doc (Flow A — no image generation) and returns the
    /// persona ready to render.
    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona

    /// Wipes the persona doc, persona-bound subcollections, and Storage
    /// tree under `personas/{uid}/`. The user root doc, premium mirror, and
    /// fcm tokens are preserved server-side. Must run before the local
    /// SwiftData wipe — without it, the next onboarding's snapshot listener
    /// resurrects the prior persona from the cached Firestore doc.
    func deleteUserData(uid: String) async throws
}

struct MockPersonaBackend: PersonaBackend {
    nonisolated init() {}

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String, requestID: String) async throws -> Persona {
        try await Task.sleep(for: .seconds(2.5))
        return mockPersona(from: snapshot)
    }

    func cancelPersonaCreation(uid: String, requestID: String) async throws -> Bool { false }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        try await Task.sleep(for: .seconds(1.5))
        return mockPersona(from: snapshot)
    }

    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        try await Task.sleep(for: .milliseconds(300))
        var persona = Persona.preview
        persona.displayName = presetId.capitalized
        return persona
    }

    func deleteUserData(uid: String) async throws {
        try await Task.sleep(for: .milliseconds(300))
    }

    private func mockPersona(from snapshot: PersonaInput.Snapshot) -> Persona {
        // The mock has no real images; PersonaImage falls back to the
        // PersonaMark rings for non-http(s) schemes.
        let placeholder = URL(string: "mock-portrait://\(UUID().uuidString)")
        return Persona(
            id: "main",
            displayName: snapshot.displayName,
            relationship: snapshot.relationship,
            age: snapshot.age,
            gender: snapshot.gender,
            personalityTraits: Array(snapshot.personalityTraits).sorted(),
            interests: Array(snapshot.interests).sorted(),
            textingStyle: snapshot.textingStyle,
            textingFrequency: snapshot.textingFrequency,
            appearancePrompt: snapshot.appearancePrompt,
            referenceStoragePath: nil,
            referenceURL: placeholder,
            headshotStoragePath: nil,
            headshotURL: placeholder,
            fullBodyStoragePath: nil,
            fullBodyURL: placeholder,
            createdAt: .now,
            updatedAt: .now
        )
    }
}

@Observable
final class PersonaService {
    let backend: PersonaBackend

    init(backend: PersonaBackend) {
        self.backend = backend
    }

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String, requestID: String) async throws -> Persona {
        try await backend.onboardCreatePersona(snapshot, uid: uid, requestID: requestID)
    }

    /// Returns true if generation committed before cancellation reached the server.
    func cancelPersonaCreation(uid: String, requestID: String) async throws -> Bool {
        try await backend.cancelPersonaCreation(uid: uid, requestID: requestID)
    }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        try await backend.regeneratePersonaImages(uid: uid, snapshot: snapshot)
    }

    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        try await backend.selectPresetPersona(presetId: presetId, uid: uid)
    }

    func deleteUserData(uid: String) async throws {
        try await backend.deleteUserData(uid: uid)
    }
}
