import Foundation
import PersonalFirebase
import PersonalDiagnostics

/// Real `PersonaBackend` — calls the persona cloud functions.
///
/// We deliberately bypass `PersonalFirebase.OpenAI<R>` here: that wrapper
/// uses the Firebase SDK's default callable timeout (~70s) which is shorter
/// than gpt-image-2's reference-sheet generation. Instead we configure the
/// callable directly with a per-call timeout that matches each cloud
/// function's `timeoutSeconds`.
struct FirebasePersonaBackend: PersonaBackend {
    /// 10 minutes — matches the gpt-image-2 reference-sheet functions.
    private static let imageGenTimeout: TimeInterval = 600
    /// 70 seconds — matches the SDK default and the lightweight callables
    /// (`deleteUserData` server-side `timeoutSeconds: 60`).
    private static let lightCallTimeout: TimeInterval = 70

    func onboardCreatePersona(_ snapshot: PersonaInput.Snapshot, uid: String, requestID: String) async throws -> Persona {
        AppDiagnostics.creation.info("Custom persona creation requested")
        let context = OnboardCreatePersonaContext(snapshot: snapshot, requestID: requestID)
        do {
            let response: OnboardCreatePersonaResponse = try await Self.callOnMain(
                functionName: "onboardCreatePersona",
                context: context,
                timeoutSeconds: Self.imageGenTimeout
            )
            AppDiagnostics.creation.info("Custom persona creation completed")
            return persona(from: response, snapshot: snapshot)
        } catch {
            AppDiagnostics.creation.error("Custom persona callable failed: \(error)")
            let nsError = error as NSError
            if nsError.domain == FunctionsErrorDomain,
               let code = FunctionsErrorCode(rawValue: nsError.code),
               [.invalidArgument, .failedPrecondition, .resourceExhausted, .alreadyExists, .permissionDenied, .unauthenticated].contains(code) {
                throw PersonaBackendError.creationRejected(error.localizedDescription)
            }
            // A transport error does not mean the server stopped generation.
            // The durable observer remains responsible for resolving the job.
            throw error
        }
    }

    func cancelPersonaCreation(uid: String, requestID: String) async throws -> Bool {
        let response: CancelPersonaCreationResponse = try await Self.callOnMain(
            functionName: "cancelPersonaCreation",
            context: CancelPersonaCreationContext(requestID: requestID),
            timeoutSeconds: 15
        )
        return response.completed
    }

    func deleteUserData(uid: String) async throws {
        let _: DeleteUserDataResponse = try await Self.callOnMain(
            functionName: "deleteUserData",
            context: EmptyContext(),
            timeoutSeconds: Self.lightCallTimeout
        )
    }

    func regeneratePersonaImages(uid: String, snapshot: PersonaInput.Snapshot) async throws -> Persona {
        let response: RegeneratePersonaImagesResponse = try await Self.callOnMain(
            functionName: "regeneratePersonaImages",
            context: EmptyContext(),
            timeoutSeconds: Self.imageGenTimeout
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

    func selectPresetPersona(presetId: String, uid: String) async throws -> Persona {
        let context = SelectPresetPersonaContext(
            presetId: presetId,
            userTimezone: TimeZone.current.identifier
        )
        let response: SelectPresetPersonaResponse = try await Self.callOnMain(
            functionName: "selectPresetPersona",
            context: context,
            timeoutSeconds: Self.lightCallTimeout
        )
        return response.toPersona()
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
        context: RequestContext,
        timeoutSeconds: TimeInterval
    ) async throws -> R {
        // No retries: the call triggers paid Replicate generations. The user
        // can re-tap "Try again" / "Regenerate" on failure.
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }

        if ["onboardCreatePersona", "regeneratePersonaImages", "selectPresetPersona"].contains(functionName) {
            do {
                try await AIConsentStore.shared.requirePermission()
            } catch {
                // No generation was started: don't wait for a job that cannot exist.
                throw PersonaBackendError.creationRejected(error.localizedDescription)
            }
        }

        let callable = Functions.functions().httpsCallable(functionName)
        callable.timeoutInterval = timeoutSeconds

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
    case creationRejected(String)

    var errorDescription: String? {
        switch self {
        case .creationRejected(let message): message
        case .callFailed: "We couldn't reach the server. Try again."
        case .invalidResponse: "The server replied with an unexpected payload."
        }
    }
}

struct OnboardCreatePersonaContext: RequestContext {
    let snapshot: PersonaInput.Snapshot
    let requestID: String

    var dictionary: [String: any Sendable] {
        [
            "requestID": requestID,
            "displayName": snapshot.displayName,
            "relationship": snapshot.relationship.rawValue,
            "age": snapshot.age,
            "gender": snapshot.gender.rawValue,
            "personalityTraits": Array(snapshot.personalityTraits).sorted(),
            "interests": Array(snapshot.interests).sorted(),
            "textingStyle": snapshot.textingStyle.rawValue,
            "textingFrequency": snapshot.textingFrequency.rawValue,
            "appearancePrompt": snapshot.appearancePrompt,
            "notes": snapshot.notes,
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

struct DeleteUserDataResponse: DecodableResponse {
    let ok: Bool
}

struct SelectPresetPersonaContext: RequestContext {
    let presetId: String
    let userTimezone: String

    var dictionary: [String: any Sendable] {
        ["presetId": presetId, "userTimezone": userTimezone]
    }
}

/// Mirrors the `selectPresetPersona` callable's return shape (the persona
/// descriptor copied onto `persona/main`). `wardrobe` is intentionally omitted
/// — the Swift `Persona` model doesn't carry it (it's server-only).
struct SelectPresetPersonaResponse: DecodableResponse {
    let displayName: String
    let relationship: Relationship
    let age: Int?
    let gender: Gender
    let personalityTraits: [String]
    let interests: [String]
    let textingStyle: TextingStyle
    let textingFrequency: TextingFrequency
    let appearancePrompt: String
    let notes: String?
    let backstory: PersonaBackstory?
    let timezone: String?
    let referenceStoragePath: String?
    let referenceURL: URL?
    let headshotStoragePath: String?
    let headshotURL: URL?
    let fullBodyStoragePath: String?
    let fullBodyURL: URL?
    let regenerateCount: Int

    func toPersona() -> Persona {
        let now = Date.now
        return Persona(
            id: Persona.defaultId,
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
            backstory: backstory,
            referenceStoragePath: referenceStoragePath,
            referenceURL: referenceURL,
            headshotStoragePath: headshotStoragePath,
            headshotURL: headshotURL,
            fullBodyStoragePath: fullBodyStoragePath,
            fullBodyURL: fullBodyURL,
            createdAt: now,
            updatedAt: now,
            regenerateCount: regenerateCount,
            timezone: timezone
        )
    }
}
