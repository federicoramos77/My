import Foundation
import PersonalFirebase

/// Real `PersonaBackend` — calls the `onboardCreatePersona` Cloud Function.
///
/// We deliberately bypass `PersonalFirebase.OpenAI<R>` here: that wrapper uses
/// the Firebase SDK's default callable timeout (~70s) which is shorter than
/// gpt-image-2's reference-sheet generation. Instead we configure the
/// callable directly with a 10-minute timeout matching the cloud function's
/// `timeoutSeconds: 600`.
struct FirebasePersonaBackend: PersonaBackend {
    /// Matches `onboardCreatePersona`'s server-side `timeoutSeconds: 600`.
    private static let callTimeoutSeconds: TimeInterval = 600

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String) async throws -> Persona {
        let context = OnboardCreatePersonaContext(snapshot: snapshot)
        let response: OnboardCreatePersonaResponse = try await Self.callOnMain(
            functionName: "onboardCreatePersona",
            context: context
        )
        guard let url = URL(string: response.referenceURL) else {
            throw PersonaBackendError.invalidResponse
        }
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
            referenceURL: url,
            createdAt: now,
            updatedAt: now
        )
    }

    @MainActor
    private static func callOnMain<R: DecodableResponse>(
        functionName: String,
        context: RequestContext
    ) async throws -> R {
        // No retries: the call triggers a paid Replicate generation. The user
        // can re-tap "Try again" from GeneratingView on failure.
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
        ]
    }
}

struct OnboardCreatePersonaResponse: DecodableResponse {
    let personaId: String
    let referenceURL: String
}
