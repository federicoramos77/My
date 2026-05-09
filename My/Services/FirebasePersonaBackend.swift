import Foundation
import PersonalFirebase

/// Real `PersonaBackend` — calls the persona cloud functions.
///
/// We deliberately bypass `PersonalFirebase.OpenAI<R>` here: that wrapper
/// uses the Firebase SDK's default callable timeout (~70s) which is shorter
/// than gpt-image-2's reference-sheet generation. Instead we configure
/// the callable directly with a 10-minute timeout matching the cloud
/// function's `timeoutSeconds: 600`.
struct FirebasePersonaBackend: PersonaBackend {
    /// Matches the cloud functions' server-side `timeoutSeconds: 600`.
    private static let callTimeoutSeconds: TimeInterval = 600

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        let context = OnboardCreatePersonaContext(snapshot: snapshot)
        let response: OnboardCreatePersonaResponse = try await Self.callOnMain(
            functionName: "onboardCreatePersona",
            context: context
        )
        return persona(from: response, snapshot: snapshot)
    }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        let response: RegeneratePersonaImagesResponse = try await Self.callOnMain(
            functionName: "regeneratePersonaImages",
            context: EmptyContext()
        )
        // The reference is unchanged, but we don't know its path/URL from
        // this response — the Firestore listener will surface the canonical
        // doc. For the immediate UI return, we forward the new derived
        // images and leave reference fields nil (DoneView only renders
        // headshot + full body anyway).
        let now = Date.now
        return Persona(
            id: response.personaId,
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
            referenceURL: nil,
            headshotStoragePath: response.headshotStoragePath,
            headshotURL: URL(string: response.headshotURL),
            fullBodyStoragePath: response.fullBodyStoragePath,
            fullBodyURL: URL(string: response.fullBodyURL),
            createdAt: now,
            updatedAt: now,
            regenerateCount: response.regenerateCount,
            timezone: nil
        )
    }

    private func persona(
        from response: OnboardCreatePersonaResponse,
        snapshot: PersonaInput.Snapshot
    ) -> Persona {
        let now = Date.now
        return Persona(
            id: response.personaId,
            displayName: snapshot.displayName,
            relationship: snapshot.relationship,
            age: snapshot.age,
            gender: snapshot.gender,
            personalityTraits: Array(snapshot.personalityTraits).sorted(),
            interests: Array(snapshot.interests).sorted(),
            textingStyle: snapshot.textingStyle,
            textingFrequency: snapshot.textingFrequency,
            appearancePrompt: snapshot.appearancePrompt,
            referenceStoragePath: response.referenceStoragePath,
            referenceURL: URL(string: response.referenceURL),
            headshotStoragePath: response.headshotStoragePath,
            headshotURL: URL(string: response.headshotURL),
            fullBodyStoragePath: response.fullBodyStoragePath,
            fullBodyURL: URL(string: response.fullBodyURL),
            createdAt: now,
            updatedAt: now,
            regenerateCount: response.regenerateCount,
            timezone: response.timezone
        )
    }

    @MainActor
    private static func callOnMain<R: DecodableResponse>(
        functionName: String,
        context: RequestContext
    ) async throws -> R {
        // No retries: the call triggers paid Replicate generations. The user
        // can re-tap "Try again" / "Regenerate" on failure.
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }

        let callable = Functions.functions().httpsCallable(functionName)
        callable.timeoutInterval = callTimeoutSeconds

        let result = try await callable.call(context.dictionary)

        guard let resultData = result.data as? [String: any Sendable] else {
            throw PersonaBackendError.invalidResponse
        }
        let jsonData = try JSONSerialization.data(withJSONObject: resultData)
        return try JSONDecoder().decode(R.self, from: jsonData)
    }
}

enum PersonaBackendError: Error, LocalizedError {
    case callFailed
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .callFailed: "We couldn't reach the server. Try again."
        case .invalidResponse: "The server replied with an unexpected payload."
        }
    }
}

struct OnboardCreatePersonaContext: RequestContext {
    let snapshot: PersonaInput.Snapshot

    var dictionary: [String: any Sendable] {
        [
            "displayName": snapshot.displayName,
            "relationship": snapshot.relationship.rawValue,
            "age": snapshot.age,
            "gender": snapshot.gender.rawValue,
            "personalityTraits": Array(snapshot.personalityTraits).sorted(),
            "interests": Array(snapshot.interests).sorted(),
            "textingStyle": snapshot.textingStyle.rawValue,
            "textingFrequency": snapshot.textingFrequency.rawValue,
            "appearancePrompt": snapshot.appearancePrompt,
            "userTimezone": TimeZone.current.identifier,
        ]
    }
}

struct EmptyContext: RequestContext {
    var dictionary: [String: any Sendable] { [:] }
}

struct OnboardCreatePersonaResponse: DecodableResponse {
    let personaId: String
    let referenceURL: String
    let referenceStoragePath: String
    let headshotURL: String
    let headshotStoragePath: String
    let fullBodyURL: String
    let fullBodyStoragePath: String
    let regenerateCount: Int
    let timezone: String
}

struct RegeneratePersonaImagesResponse: DecodableResponse {
    let personaId: String
    let headshotURL: String
    let headshotStoragePath: String
    let fullBodyURL: String
    let fullBodyStoragePath: String
    let regenerateCount: Int
}
