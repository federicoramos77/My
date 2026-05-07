import Foundation

protocol PersonaBackend: Sendable {
    /// Creates the persona server-side: validates input, generates the
    /// reference sheet via `openai/gpt-image-2`, derives headshot + full
    /// body from it, uploads all three to Storage, writes the persona doc,
    /// and returns a Persona ready to render.
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona

    /// Regenerates the user-visible images (headshot + full body) using
    /// the existing reference as the identity anchor. The reference itself
    /// is preserved so the persona's underlying identity stays stable.
    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona
}

struct MockPersonaBackend: PersonaBackend {
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        try await Task.sleep(for: .seconds(2.5))
        return mockPersona(from: snapshot)
    }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        try await Task.sleep(for: .seconds(1.5))
        return mockPersona(from: snapshot)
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

final class PersonaService: Sendable {
    let backend: PersonaBackend

    init(backend: PersonaBackend) {
        self.backend = backend
    }

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        try await backend.onboardCreatePersona(snapshot, uid: uid)
    }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        try await backend.regeneratePersonaImages(uid: uid, snapshot: snapshot)
    }
}
