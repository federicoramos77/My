import Foundation

protocol PersonaBackend: Sendable {
    /// Creates the persona server-side: validates input, generates the
    /// reference sheet via `openai/gpt-image-2`, uploads it to Storage,
    /// writes the persona doc, and returns a Persona ready to render.
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona
}

struct MockPersonaBackend: PersonaBackend {
    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        try await Task.sleep(for: .seconds(2.5))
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
            // The mock has no real image; PersonaImage falls back to the
            // PersonaMark rings for non-http(s) schemes.
            referenceURL: URL(string: "mock-portrait://\(UUID().uuidString)"),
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
}
