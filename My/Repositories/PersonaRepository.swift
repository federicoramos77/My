import Foundation
import OSLog
import PersonalFirebase

@Observable
@MainActor
final class PersonaRepository {
    private(set) var persona: Persona?
    private(set) var hasLoaded: Bool = false
    /// `true` once the user has either completed onboarding in this session OR
    /// the initial Firestore snapshot resolved with a persona doc already
    /// present (returning user). Drives the AppRouter transition to chat.
    private(set) var onboardingCompleted: Bool = false

    private var listener: ListenerRegistration?
    private var listeningUid: String?

    func bootstrap(uid: String) async {
        guard listeningUid != uid else { return }
        teardown()
        listeningUid = uid
        let docRef = Firestore.firestore().document("users/\(uid)/persona/main")

        listener = docRef.addSnapshotListener { [weak self] snapshot, error in
            guard let self else { return }
            if let error {
                Log.persona.error("Snapshot error: \(error.localizedDescription, privacy: .public)")
            }
            let parsed = snapshot.flatMap { Self.parse(snapshot: $0) }
            Task { @MainActor [weak self] in
                self?.applySnapshot(persona: parsed)
            }
        }

        if DebugFlags.seedFakePersona {
            persona = .preview
            onboardingCompleted = true
            hasLoaded = true
            Log.persona.info("PersonaRepository seeded with preview persona (debug flag).")
        }
    }

    private func applySnapshot(persona parsed: Persona?) {
        let isFirstSnapshot = !hasLoaded
        persona = parsed
        if isFirstSnapshot, parsed != nil {
            // Returning user: persona doc already exists at launch — skip
            // onboarding and route straight to chat.
            onboardingCompleted = true
        }
        hasLoaded = true
        Log.persona.info(
            "Persona snapshot: \(parsed?.displayName ?? "nil", privacy: .public) (committed=\(self.onboardingCompleted, privacy: .public))"
        )
    }

    /// Called from OnboardingFlow when the user taps "Say hi" on DoneView,
    /// or any explicit moment the user confirms onboarding completion.
    func markOnboardingCompleted() {
        onboardingCompleted = true
        Log.persona.info("Onboarding committed by user.")
    }

    /// Called from DeleteDataView. Reverts the local-only commit flag so the
    /// user is routed back to onboarding immediately. The Firestore listener
    /// will reconcile `persona` to nil once the server-side delete finishes
    /// (or stay stale until then — acceptable for v1's "fake delete").
    func resetForDelete() {
        persona = nil
        onboardingCompleted = false
        Log.persona.info("Persona repo reset (delete data).")
    }

    /// Test/preview helper. Sets the persona without going through Firestore.
    func setForPreview(_ p: Persona?) {
        persona = p
        onboardingCompleted = (p != nil)
        hasLoaded = true
    }

    func teardown() {
        listener?.remove()
        listener = nil
        listeningUid = nil
    }

    // MARK: - Snapshot parsing

    private static func parse(snapshot: DocumentSnapshot) -> Persona? {
        guard snapshot.exists, let data = snapshot.data() else { return nil }
        guard
            let displayName = data["displayName"] as? String,
            let relationshipRaw = data["relationship"] as? String,
            let relationship = Relationship(rawValue: relationshipRaw),
            let genderRaw = data["gender"] as? String,
            let gender = Gender(rawValue: genderRaw),
            let traits = data["personalityTraits"] as? [String],
            let interests = data["interests"] as? [String],
            let textingStyleRaw = data["textingStyle"] as? String,
            let textingStyle = TextingStyle(rawValue: textingStyleRaw),
            let textingFrequencyRaw = data["textingFrequency"] as? String,
            let textingFrequency = TextingFrequency(rawValue: textingFrequencyRaw),
            let appearancePrompt = data["appearancePrompt"] as? String
        else {
            Log.persona.error("Persona doc missing required fields.")
            return nil
        }

        let age: Int?
        if let ageInt = data["age"] as? Int {
            age = ageInt
        } else if let ageDouble = data["age"] as? Double {
            age = Int(ageDouble)
        } else {
            age = nil
        }

        let referenceURL = (data["referenceURL"] as? String).flatMap(URL.init(string:))
        let headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:))
        let fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:))

        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? .now
        let updatedAt = (data["updatedAt"] as? Timestamp)?.dateValue() ?? createdAt

        return Persona(
            id: snapshot.documentID,
            displayName: displayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: traits,
            interests: interests,
            textingStyle: textingStyle,
            textingFrequency: textingFrequency,
            appearancePrompt: appearancePrompt,
            referenceStoragePath: data["referenceStoragePath"] as? String,
            referenceURL: referenceURL,
            headshotStoragePath: data["headshotStoragePath"] as? String,
            headshotURL: headshotURL,
            fullBodyStoragePath: data["fullBodyStoragePath"] as? String,
            fullBodyURL: fullBodyURL,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
