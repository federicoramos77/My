import Foundation
import OSLog
import PersonalFirebase

protocol PersonaJobObserving: Sendable {
    @MainActor
    func observe(
        uid: String,
        expectedKind: PersonaJobKind,
        mode: PersonaJobAttachMode,
        requestID: String?
    ) -> AsyncStream<PersonaJobOutcome>
    @MainActor
    func detach()
}

enum PersonaJobOutcome: Sendable, Equatable {
    case running
    case readyAfterCreate(Persona)
    case readyAfterRegenerate(RegeneratePayload)
    case failed(reason: String)

    struct RegeneratePayload: Sendable, Equatable {
        let headshotURL: URL
        let headshotStoragePath: String
        let fullBodyURL: URL
        let fullBodyStoragePath: String
        let regenerateCount: Int
    }
}

enum PersonaJobAttachMode: Sendable {
    /// The client is initiating a fresh job — the callable was either just
    /// invoked or is about to be. The doc may still hold the previous
    /// install's persona (the iOS keychain restores the same Anonymous Auth
    /// uid after reinstall, so `users/{uid}/persona/main` survives until the
    /// callable rewrites it). Ignore any terminal outcome until we observe
    /// a matching `.running` confirming THIS attempt is in flight.
    case freshStart
    /// Re-attaching to a job that was already underway (cold-launch
    /// recovery). The job may have completed while the app was killed, so
    /// any matching outcome is treated as authoritative without first
    /// requiring `.running`.
    case resumeExisting
}

/// Subscribes to `users/{uid}/persona/main` and translates snapshot changes
/// into `PersonaJobOutcome` events. The Firestore SDK reattaches its
/// listener on app resume, so this survives backgrounding in a way that the
/// raw HTTPS-callable URLSession does not.
@MainActor
final class PersonaJobObserver: PersonaJobObserving {
    /// 600s function timeout + 60s slack. If neither the function nor the
    /// listener has resolved by then, surface a generation-timeout failure
    /// rather than spin forever.
    static let resolveTimeoutSeconds: TimeInterval = 660

    private var registration: ListenerRegistration?
    private var continuation: AsyncStream<PersonaJobOutcome>.Continuation?
    private var timeoutTask: Task<Void, Never>?
    private var hasSeenMatchingRunning: Bool = false

    nonisolated init() {}

    func observe(
        uid: String,
        expectedKind: PersonaJobKind,
        mode: PersonaJobAttachMode,
        requestID: String? = nil
    ) -> AsyncStream<PersonaJobOutcome> {
        detach()
        let docRef = Firestore.firestore().document("users/\(uid)/persona/main")
        return AsyncStream { continuation in
            self.continuation = continuation
            self.registration = docRef.addSnapshotListener { [weak self] snapshot, error in
                Task { @MainActor [weak self] in
                    self?.handle(
                        snapshot: snapshot,
                        error: error,
                        expectedKind: expectedKind,
                        mode: mode,
                        requestID: requestID
                    )
                }
            }
            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Self.resolveTimeoutSeconds))
                guard !Task.isCancelled else { return }
                self?.emit(.failed(reason: "Generation timed out."))
                self?.detach()
            }
            continuation.onTermination = { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.detach() }
            }
        }
    }

    func detach() {
        registration?.remove()
        registration = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation?.finish()
        continuation = nil
        hasSeenMatchingRunning = false
    }

    private func handle(
        snapshot: DocumentSnapshot?,
        error: Error?,
        expectedKind: PersonaJobKind,
        mode: PersonaJobAttachMode,
        requestID: String?
    ) {
        if let error {
            Log.persona.error("PersonaJobObserver snapshot error: \(error.localizedDescription, privacy: .public)")
            return
        }
        guard let snapshot else { return }
        // Cached snapshots can replay a previous persona's doc before the
        // server confirms a delete + new write — promoting that to
        // `.readyAfterCreate` would resurrect the deleted persona.
        if snapshot.metadata.isFromCache { return }
        guard let data = snapshot.data() else {
            if requestID != nil, mode == .resumeExisting || hasSeenMatchingRunning {
                emit(.failed(reason: "This creation is no longer active. You can try again or choose a ready-made persona."))
                detach()
            }
            return
        }
        guard let outcome = Self.parse(data: data, expectedKind: expectedKind, requestID: requestID) else { return }

        if case .running = outcome {
            hasSeenMatchingRunning = true
        }

        guard Self.shouldEmit(
            outcome: outcome,
            hasSeenMatchingRunning: hasSeenMatchingRunning,
            mode: mode,
            matchesRequestID: requestID.map { id in
                ((data["job"] as? [String: Any])?["id"] as? String) == id || (data["creationRequestID"] as? String) == id
            } ?? false
        ) else {
            Log.persona.info("PersonaJobObserver ignoring stale snapshot pre-running.")
            return
        }

        emit(outcome)
        if case .running = outcome { return }
        detach()
    }

    /// In `.freshStart` mode, a terminal outcome (`.readyAfterCreate`,
    /// `.readyAfterRegenerate`, `.failed`) parsed from the doc's *first*
    /// snapshot is suspicious — it's almost certainly the previous persona
    /// (or previous job's failure), not the attempt we just kicked off. Wait
    /// for the server-side `.running` write to confirm this is our run.
    nonisolated static func shouldEmit(
        outcome: PersonaJobOutcome,
        hasSeenMatchingRunning: Bool,
        mode: PersonaJobAttachMode,
        matchesRequestID: Bool = false
    ) -> Bool {
        if matchesRequestID { return true }
        switch mode {
        case .resumeExisting:
            return true
        case .freshStart:
            switch outcome {
            case .running:
                return true
            case .readyAfterCreate, .readyAfterRegenerate, .failed:
                return hasSeenMatchingRunning
            }
        }
    }

    private func emit(_ outcome: PersonaJobOutcome) {
        continuation?.yield(outcome)
    }

    nonisolated static func parse(
        data: [String: Any],
        expectedKind: PersonaJobKind,
        requestID: String? = nil
    ) -> PersonaJobOutcome? {
        if let requestID {
            let jobID = (data["job"] as? [String: Any])?["id"] as? String
            let completedID = data["creationRequestID"] as? String
            if (jobID ?? completedID) != requestID {
                return .failed(reason: "This creation is no longer active. You can try again or choose a ready-made persona.")
            }
        }
        if let job = data["job"] as? [String: Any] {
            let kindRaw = job["kind"] as? String
            guard kindRaw == expectedKind.rawValue else { return nil }
            switch job["status"] as? String {
            case "running":
                return .running
            case "failed":
                let reason = (job["error"] as? String) ?? "Generation failed."
                return .failed(reason: reason)
            default:
                return nil
            }
        }

        switch expectedKind {
        case .create:
            return parseCreateReady(from: data)
        case .regenerateImages:
            return parseRegenerateReady(from: data)
        }
    }

    nonisolated private static func parseCreateReady(from data: [String: Any]) -> PersonaJobOutcome? {
        guard let persona = persona(from: data) else { return nil }
        return .readyAfterCreate(persona)
    }

    nonisolated private static func parseRegenerateReady(from data: [String: Any]) -> PersonaJobOutcome? {
        guard
            let headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:)),
            let headshotStoragePath = data["headshotStoragePath"] as? String,
            let fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:)),
            let fullBodyStoragePath = data["fullBodyStoragePath"] as? String
        else { return nil }
        let count = FirestoreCoercion.int(data["regenerateCount"]) ?? 0
        return .readyAfterRegenerate(
            PersonaJobOutcome.RegeneratePayload(
                headshotURL: headshotURL,
                headshotStoragePath: headshotStoragePath,
                fullBodyURL: fullBodyURL,
                fullBodyStoragePath: fullBodyStoragePath,
                regenerateCount: count
            )
        )
    }

    nonisolated private static func persona(from data: [String: Any]) -> Persona? {
        guard
            let displayName = data["displayName"] as? String,
            let relationshipRaw = data["relationship"] as? String,
            let relationship = Relationship(rawValue: relationshipRaw),
            let genderRaw = data["gender"] as? String,
            let gender = Gender(rawValue: genderRaw),
            let textingStyleRaw = data["textingStyle"] as? String,
            let textingStyle = TextingStyle(rawValue: textingStyleRaw),
            let textingFrequencyRaw = data["textingFrequency"] as? String,
            let textingFrequency = TextingFrequency(rawValue: textingFrequencyRaw),
            let appearancePrompt = data["appearancePrompt"] as? String
        else { return nil }

        guard
            let referenceStoragePath = data["referenceStoragePath"] as? String,
            let referenceURL = (data["referenceURL"] as? String).flatMap(URL.init(string:)),
            let headshotStoragePath = data["headshotStoragePath"] as? String,
            let headshotURL = (data["headshotURL"] as? String).flatMap(URL.init(string:)),
            let fullBodyStoragePath = data["fullBodyStoragePath"] as? String,
            let fullBodyURL = (data["fullBodyURL"] as? String).flatMap(URL.init(string:))
        else { return nil }

        let age = FirestoreCoercion.int(data["age"])
        let traits = (data["personalityTraits"] as? [String]) ?? []
        let interests = (data["interests"] as? [String]) ?? []
        let notes = (data["notes"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let regenerateCount = FirestoreCoercion.int(data["regenerateCount"]) ?? 0

        let backstory: PersonaBackstory? = {
            guard let raw = data["backstory"] else { return nil }
            guard let bytes = try? JSONSerialization.data(withJSONObject: raw) else {
                return nil
            }
            return try? JSONDecoder().decode(PersonaBackstory.self, from: bytes)
        }()

        let now = Date.now
        return Persona(
            id: "main",
            displayName: displayName,
            relationship: relationship,
            age: age,
            gender: gender,
            personalityTraits: traits,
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
            regenerateCount: regenerateCount
        )
    }
}
