import Foundation
import OSLog
@preconcurrency import PersonalFirebase
import Synchronization

/// Real `ChatStreamer`. The `chat` callable only kicks a turn off; the reply
/// arrives on `users/{uid}/chatResponses/{turnId}`, which the server writes
/// bubble by bubble with realistic typing delays (`typingDelayMs` in
/// `chat.ts`). The doc key is the client-supplied turn id, so both sides
/// agree on it without a kickoff round-trip.
///
/// The doc, not the callable, is authoritative: the callable stays open for
/// the whole pacing window, so a backgrounded app's suspended URLSession
/// throws even when the server finishes fine. Its first server snapshot
/// means the server owns the turn; callable errors after that are ignored.
/// Photo bytes ride the doc too (an `image` update after `status: "done"`),
/// so they survive backgrounding as well.
///
/// The streamer never deletes the doc — `deleteReply` does, once the turn is
/// settled. TTL on `expiresAt` is the backstop.
struct FirebaseChatStreamer: ChatStreamer {
    /// Matches the chat function's server-side `timeoutSeconds: 600`.
    private static let chatTimeout: TimeInterval = 600
    /// A kickoff whose response was lost may still have reached the server,
    /// so a failed callable waits this long for the doc before giving up.
    private static let handoffGrace: Duration = .seconds(10)

    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        guard let persona = personaSnapshot else {
            return AsyncThrowingStream { $0.finish(throwing: ChatStreamerError.missingPersona) }
        }
        let request = chatRequestDictionary(
            userMessageId: userMessageId,
            persona: persona,
            history: Self.trimmedHistory(history),
            memories: memories,
            personaSelfFacts: personaSelfFacts,
            lastMessageISO: lastMessageISO
        )
        return Self.authoritativeStream(
            doc: Self.observeResponseDoc(turnId: userMessageId),
            kickoff: {
                do {
                    return try await Self.callChat(request: request)
                } catch {
                    if !Task.isCancelled {
                        Log.chat.notice("chat kickoff failed turn=\(userMessageId, privacy: .public) code=\(ChatErrorClassifier.classify(error).code, privacy: .public)")
                    }
                    throw error
                }
            },
            handoffGrace: Self.handoffGrace
        )
    }

    func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error> {
        Self.observeResponseDoc(turnId: turnId, endsWhenMissing: true)
    }

    func replyState(turnId: String) async throws -> ReplyDocState {
        let snapshot = try await Self.responseDoc(turnId: turnId).getDocument(source: .server)
        return ReplyDocState(data: snapshot.data(), now: Date())
    }

    func clearReply(turnId: String) async throws {
        try await Self.responseDoc(turnId: turnId).delete()
    }

    func deleteReply(turnId: String) {
        Task {
            do {
                try await Self.responseDoc(turnId: turnId).delete()
            } catch {
                Log.chat.warning("chatResponse delete failed turn=\(turnId, privacy: .public) code=\(ChatErrorClassifier.classify(error).code, privacy: .public)")
            }
        }
    }

    // MARK: - Claim / callable race

    /// Forwards `doc` and runs `kickoff` alongside it. `ok: false` ends the
    /// stream with `.error`; any `ok: true` (including `alreadyClaimed`)
    /// leaves the doc to deliver the reply. A kickoff error before `.claimed`
    /// waits `handoffGrace` for the claim, then throws `ChatHandoffError`;
    /// after `.claimed` it is ignored. Doc errors propagate as thrown errors.
    nonisolated static func authoritativeStream(
        doc: AsyncThrowingStream<StreamEvent, Error>,
        kickoff: @escaping @Sendable () async throws -> ChatKickoffDTO,
        handoffGrace: Duration
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let race = KickoffRace(continuation: continuation, handoffGrace: handoffGrace)
        continuation.onTermination = { _ in race.terminate() }
        race.track(Task {
            do {
                for try await event in doc {
                    race.forward(event)
                }
                race.finish()
            } catch {
                race.finish(throwing: error)
            }
        })
        race.track(Task {
            do {
                let result = try await kickoff()
                race.kickoffReturned(result)
            } catch {
                race.kickoffFailed(error)
            }
        })
        return stream
    }

    // MARK: - Response-doc listener

    private static func responseDoc(turnId: String) async throws -> DocumentReference {
        let uid = try await currentUid()
        return Firestore.firestore().document("users/\(uid)/chatResponses/\(turnId)")
    }

    /// Finishes once `status == "done"` (with any photo settled) or
    /// `"error"` is observed, or when the consumer goes away. A kickoff
    /// listens before the server creates the doc, so only an attach treats a
    /// missing doc as the end: launch recovery or a wipe deleted it.
    private static func observeResponseDoc(
        turnId: String,
        endsWhenMissing: Bool = false
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                continuation.yield(.status(.thinking))
                do {
                    let docRef = try await responseDoc(turnId: turnId)
                    try await translate(
                        snapshots(of: docRef, endsWhenMissing: endsWhenMissing),
                        turnId: turnId,
                        into: continuation
                    )
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private static func snapshots(
        of docRef: DocumentReference,
        endsWhenMissing: Bool
    ) -> AsyncThrowingStream<ResponseDocSnapshot, Error> {
        AsyncThrowingStream { inner in
            // A cached doc the server confirms unchanged arrives only as a
            // metadata change; without them, attaching to a finished reply
            // already in the cache never yields.
            nonisolated(unsafe) let registration = docRef.addSnapshotListener(includeMetadataChanges: true) { snap, err in
                if let err {
                    inner.finish(throwing: err)
                    return
                }
                // Cached snapshots can replay an older state right after the
                // doc is created — let the server confirmation win so we
                // don't yield ghost bubbles.
                guard let snap, !snap.metadata.isFromCache else { return }
                guard snap.exists else {
                    if endsWhenMissing { inner.finish() }
                    return
                }
                guard let data = snap.data() else { return }
                guard let parsed = ResponseDocSnapshot(data: data) else {
                    Log.chat.warning("Skipping unparseable chatResponse snapshot.")
                    return
                }
                inner.yield(parsed)
            }
            inner.onTermination = { _ in
                registration.remove()
            }
        }
    }

    private static func translate(
        _ snapshots: AsyncThrowingStream<ResponseDocSnapshot, Error>,
        turnId: String,
        into continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation
    ) async throws {
        var claimed = false
        var emittedBubbleIds: Set<String> = []
        var photoIntentHandled = false
        var factsEmitted = false

        for try await snapshot in snapshots {
            if !claimed {
                claimed = true
                continuation.yield(.claimed)
            }

            if snapshot.status == "error" {
                continuation.yield(.error(
                    code: snapshot.errorCode ?? "unknown",
                    message: snapshot.errorMessage ?? "Generation failed."
                ))
                return
            }

            // Bubbles always arrive in `sequence` order on the wire, but
            // sort defensively in case the listener delivers an out-of-
            // order snapshot mid-update.
            let sorted = snapshot.bubbles.sorted { $0.sequence < $1.sequence }
            for bubble in sorted where !emittedBubbleIds.contains(bubble.id) {
                emittedBubbleIds.insert(bubble.id)
                continuation.yield(.bubble(
                    id: canonicalBubbleId(bubble.id),
                    text: bubble.text.chatSafe
                ))
            }

            guard snapshot.status == "done" else { continue }

            // Fact candidates only land in the final write — emit once.
            if !factsEmitted {
                factsEmitted = true
                for candidate in snapshot.userFactCandidates {
                    continuation.yield(.userFactCandidate(
                        text: candidate.text,
                        importance: candidate.importance
                    ))
                }
                for candidate in snapshot.selfFactCandidates {
                    guard let kind = SelfFactKind(rawValue: candidate.kind) else {
                        Log.chat.warning("Skipping self-fact with unknown kind=\(candidate.kind, privacy: .public).")
                        continue
                    }
                    continuation.yield(.selfFactCandidate(
                        text: candidate.text,
                        kind: kind,
                        importance: candidate.importance
                    ))
                }
            }

            if let intent = snapshot.photoIntent {
                let framing = PhotoFraming(rawValue: intent.framing) ?? .selfie
                if !photoIntentHandled {
                    photoIntentHandled = true
                    continuation.yield(.photoIntent(id: intent.id, framing: framing))
                }
                if let image = snapshot.image {
                    continuation.yield(.photo(
                        id: canonicalBubbleId(image.intentId),
                        base64: image.base64Image,
                        mimeType: image.mimeType,
                        scene: image.scene,
                        framing: framing
                    ))
                } else if snapshot.imageFailed {
                    continuation.yield(.photoFailed(id: intent.id))
                } else {
                    // status: done but image still in flight — wait for
                    // the follow-up snapshot. Yielding .done now would
                    // freeze the photo bubble in "sending" forever.
                    continue
                }
            }

            continuation.yield(.done(responseId: turnId))
            return
        }
    }

    // MARK: - Callable plumbing

    @MainActor
    private static func callChat(request: [String: any Sendable]) async throws -> ChatKickoffDTO {
        try await Self.ensureSignedIn()
        try await AIConsentStore.shared.requirePermission()
        let callable = Functions.functions().httpsCallable("chat")
        callable.timeoutInterval = Self.chatTimeout
        let result = try await callable.call(request)
        return try Self.decode(result.data, as: ChatKickoffDTO.self)
    }

    private static func ensureSignedIn() async throws {
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
    }

    @MainActor
    private static func currentUid() async throws -> String {
        try await ensureSignedIn()
        guard let uid = Auth.auth().currentUser?.uid else {
            throw ChatStreamerError.notAuthenticated
        }
        return uid
    }

    private static func decode<T: Decodable>(_ raw: Any?, as: T.Type) throws -> T {
        guard let dict = raw as? [String: any Sendable] else {
            throw ChatStreamerError.invalidResponse
        }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Id canonicalisation

    /// Single source of truth for the SwiftData row key derived from a
    /// server-issued bubble / photo-intent id. The cloud function emits
    /// these via Node's `crypto.randomUUID()` (lowercase canonical UUID
    /// strings). `ChatRepository.receiveChatRecovery` independently
    /// normalises the same value through `UUID(uuidString:)?.uuidString`
    /// (uppercase). Without a shared canonicalisation, a live-streamed
    /// bubble and the same bubble re-arriving via orphan-doc recovery
    /// would land under two different ids and SwiftData's case-sensitive
    /// `.unique` constraint would store both — surfaced as duplicated
    /// assistant bubbles after the user backgrounded mid-photo.
    ///
    /// Round-trips through `UUID` so any valid UUID — whatever its input
    /// case — collapses to the same uppercase canonical form. Non-UUID
    /// inputs (e.g. legacy custom ids) pass through unchanged so we
    /// don't silently rewrite keys we don't own.
    static func canonicalBubbleId(_ raw: String) -> String {
        UUID(uuidString: raw)?.uuidString ?? raw
    }

    // MARK: - Request payload builders

    private func chatRequestDictionary(
        userMessageId: String,
        persona: Persona,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> [String: any Sendable] {
        var dict: [String: any Sendable] = [
            "userMessageId": userMessageId,
            "persona": personaContextDictionary(persona),
            "history": Self.buildHistoryEntries(history),
            "memories": memories,
            "personaSelfFacts": personaSelfFacts,
            "userTimezone": TimeZone.current.identifier,
            "userNowISO": ISO8601DateFormatter.chatRequestFormatter.string(from: Date()),
        ]
        if let last = lastMessageISO {
            dict["lastMessageISO"] = last
        }
        return dict
    }

    static func trimmedHistory(_ history: [ChatMessage]) -> [ChatMessage] {
        Array(history.suffix(ChatHistoryWindow.maxTurns))
    }

    /// Past photos collapse to a text tag so the persona retains memory of
    /// where it was (without it: "I'm at a coffee shop" → "where are you?" →
    /// "I'm in my kitchen", because the photo's setting was never in the
    /// transcript). Photos in the *unanswered tail* — the run of consecutive
    /// user messages at the end of history since the last assistant reply —
    /// forward their bytes inline so the model can react to what's actually
    /// in them. Earlier photos (the model already replied past them) collapse
    /// to the placeholder so the per-turn payload stays bounded.
    ///
    /// The tail can hold more than one entry when the user fires off a photo
    /// and a follow-up text in quick succession: the text becomes "last" but
    /// the photo's bytes still need to ship or the model has nothing visual
    /// to respond to.
    static func buildHistoryEntries(_ history: [ChatMessage]) -> [[String: any Sendable]] {
        let tailStart = (history.lastIndex(where: { $0.role == .assistant }) ?? -1) + 1
        return history.enumerated().map { idx, msg in
            historyEntry(msg, forwardImageBytes: idx >= tailStart)
        }
    }

    private static func historyEntry(
        _ message: ChatMessage,
        forwardImageBytes: Bool
    ) -> [String: any Sendable] {
        var entry: [String: any Sendable] = [
            "role": message.role.rawValue,
            "text": message.historyText,
            "sentAtISO": ISO8601DateFormatter.chatRequestFormatter.string(from: message.createdAt),
        ]
        if message.role == .user,
           let data = message.imageData,
           forwardImageBytes {
            entry["text"] = message.text
            entry["imageBase64"] = data.base64EncodedString()
            entry["imageMimeType"] = message.imageMimeType ?? ChatMessage.defaultImageMimeType
        }
        return entry
    }

    private func personaContextDictionary(_ persona: Persona) -> [String: any Sendable] {
        var dict: [String: any Sendable] = [
            "displayName": persona.displayName,
            "relationship": persona.relationship.rawValue,
            "gender": persona.gender.rawValue,
            "personalityTraits": persona.personalityTraits,
            "interests": persona.interests,
            "textingStyle": persona.textingStyle.rawValue,
            "textingFrequency": persona.textingFrequency.rawValue,
        ]
        if let age = persona.age {
            dict["age"] = age
        }
        if let notes = persona.notes, !notes.isEmpty {
            dict["notes"] = notes
        }
        if let backstory = persona.backstory {
            dict["backstory"] = backstoryDictionary(backstory)
        }
        return dict
    }

    private func backstoryDictionary(_ b: PersonaBackstory) -> [String: any Sendable] {
        [
            "birthday": b.birthday,
            "birthplace": b.birthplace,
            "currentCity": b.currentCity,
            "family": familyDictionary(b.family),
            "education": b.education,
            "career": b.career,
            "closeFriends": b.closeFriends.map(closeFriendDictionary),
            "currentRelationshipStatus": b.currentRelationshipStatus,
            "formativeMoments": b.formativeMoments,
            "quirks": b.quirks,
        ]
    }

    private func familyDictionary(_ f: PersonaFamily) -> [String: any Sendable] {
        [
            "mother": parentDictionary(f.mother),
            "father": parentDictionary(f.father),
            "siblings": f.siblings.map(siblingDictionary),
            "extended": f.extended,
        ]
    }

    private func parentDictionary(_ p: PersonaParent) -> [String: any Sendable] {
        [
            "name": p.name,
            "alive": p.alive,
            "occupation": p.occupation,
            "relationship": p.relationship,
        ]
    }

    private func siblingDictionary(_ s: PersonaSibling) -> [String: any Sendable] {
        [
            "name": s.name,
            "age": s.age,
            "relationship": s.relationship,
        ]
    }

    private func closeFriendDictionary(_ f: PersonaCloseFriend) -> [String: any Sendable] {
        [
            "name": f.name,
            "howMet": f.howMet,
        ]
    }
}

extension ISO8601DateFormatter {
    /// Formatter shared by chat request payloads. Includes seconds and the
    /// device's UTC offset (e.g. "2026-05-09T23:14:00-03:00") so the server
    /// can compute time-since-last-message exactly.
    static let chatRequestFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}

private enum ChatStreamerError: LocalizedError {
    case missingPersona
    case invalidResponse
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .missingPersona: "Persona isn't loaded yet — try again in a moment."
        case .invalidResponse: "The server replied with an unexpected payload."
        case .notAuthenticated: "Couldn't authenticate — try again in a moment."
        }
    }
}

// MARK: - Kickoff race

/// State shared by the doc and kickoff tasks of `authoritativeStream`.
/// `continuation.finish` runs `onTermination` (→ `terminate`, which takes the
/// lock) synchronously, so it is only ever called after the lock is released.
nonisolated private final class KickoffRace: Sendable {
    private struct State {
        var claimed = false
        var finished = false
        var tasks: [Task<Void, Never>] = []
        var graceTimer: Task<Void, Never>?
    }

    private let state = Mutex(State())
    private let continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation
    private let handoffGrace: Duration

    init(continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation, handoffGrace: Duration) {
        self.continuation = continuation
        self.handoffGrace = handoffGrace
    }

    func track(_ task: Task<Void, Never>) {
        let alreadyFinished = state.withLock { state in
            if !state.finished { state.tasks.append(task) }
            return state.finished
        }
        if alreadyFinished { task.cancel() }
    }

    func forward(_ event: StreamEvent) {
        let graceTimer = state.withLock { state -> Task<Void, Never>? in
            guard !state.finished else { return nil }
            continuation.yield(event)
            guard case .claimed = event else { return nil }
            state.claimed = true
            defer { state.graceTimer = nil }
            return state.graceTimer
        }
        graceTimer?.cancel()
    }

    func finish(throwing error: Error? = nil) {
        let shouldFinish = state.withLock { state in
            guard !state.finished else { return false }
            state.finished = true
            return true
        }
        if shouldFinish { continuation.finish(throwing: error) }
    }

    func kickoffReturned(_ result: ChatKickoffDTO) {
        guard !result.ok else { return }
        let rejected = state.withLock { state in
            guard !state.finished else { return false }
            state.finished = true
            continuation.yield(.error(
                code: result.errorCode ?? "unknown",
                message: result.errorMessage ?? "Unknown error"
            ))
            return true
        }
        if rejected { continuation.finish() }
    }

    func kickoffFailed(_ error: Error) {
        state.withLock { state in
            guard !state.finished, !state.claimed else { return }
            let grace = handoffGrace
            state.graceTimer = Task { [self] in
                try? await Task.sleep(for: grace)
                guard !Task.isCancelled else { return }
                expireGrace(error)
            }
        }
    }

    func terminate() {
        let (tasks, graceTimer) = state.withLock { state in
            state.finished = true
            defer {
                state.tasks = []
                state.graceTimer = nil
            }
            return (state.tasks, state.graceTimer)
        }
        tasks.forEach { $0.cancel() }
        graceTimer?.cancel()
    }

    private func expireGrace(_ error: Error) {
        let expired = state.withLock { state in
            guard !state.finished, !state.claimed else { return false }
            state.finished = true
            return true
        }
        if expired { continuation.finish(throwing: ChatHandoffError(underlying: error)) }
    }
}

// MARK: - Wire DTOs

/// Kickoff response from the `chat` callable. The bubbles no longer ride
/// here — they arrive on the response doc. `alreadyClaimed` means another
/// kickoff of the same turn owns generation; the doc still carries the reply.
nonisolated struct ChatKickoffDTO: Decodable, Sendable {
    let ok: Bool
    let responseId: String?
    let errorCode: String?
    let errorMessage: String?
    let alreadyClaimed: Bool?

    init(
        ok: Bool,
        responseId: String? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        alreadyClaimed: Bool? = nil
    ) {
        self.ok = ok
        self.responseId = responseId
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.alreadyClaimed = alreadyClaimed
    }
}

/// Wire shape of `users/{uid}/chatResponses/{responseId}`. Mirrors
/// `ChatResponseDoc` in the cloud function's `chat/types.ts`. Hand-parsed
/// from `[String: Any]` so we don't pull every field through a decoder
/// when only a handful matter on each snapshot.
private struct ResponseDocSnapshot {
    let status: String
    let bubbles: [Bubble]
    let userFactCandidates: [UserFactCandidate]
    let selfFactCandidates: [SelfFactCandidate]
    let photoIntent: PhotoIntent?
    let image: ImagePayload?
    let imageFailed: Bool
    let errorCode: String?
    let errorMessage: String?

    struct Bubble {
        let id: String
        let text: String
        let sequence: Int
    }

    struct UserFactCandidate {
        let text: String
        let importance: Double
    }

    struct SelfFactCandidate {
        let text: String
        let kind: String
        let importance: Double
    }

    struct PhotoIntent {
        let id: String
        let scene: String
        let framing: String
    }

    struct ImagePayload {
        let base64Image: String
        let mimeType: String
        let intentId: String
        let framing: String
        let scene: String
    }

    init?(data: [String: Any]) {
        guard let status = data["status"] as? String else { return nil }
        self.status = status

        let bubblesRaw = data["bubbles"] as? [[String: Any]] ?? []
        self.bubbles = bubblesRaw.compactMap { dict in
            guard
                let id = dict["id"] as? String,
                let text = dict["text"] as? String,
                let sequence = FirestoreCoercion.int(dict["sequence"])
            else { return nil }
            return Bubble(id: id, text: text, sequence: sequence)
        }

        let userFacts = data["userFactCandidates"] as? [[String: Any]] ?? []
        self.userFactCandidates = userFacts.compactMap { dict in
            guard let text = dict["text"] as? String else { return nil }
            let importance = FirestoreCoercion.double(dict["importance"], fallback: 0.5)
            return UserFactCandidate(text: text, importance: importance)
        }

        let selfFacts = data["selfFactCandidates"] as? [[String: Any]] ?? []
        self.selfFactCandidates = selfFacts.compactMap { dict in
            guard
                let text = dict["text"] as? String,
                let kind = dict["kind"] as? String
            else { return nil }
            let importance = FirestoreCoercion.double(dict["importance"], fallback: 0.5)
            return SelfFactCandidate(text: text, kind: kind, importance: importance)
        }

        if let pi = data["photoIntent"] as? [String: Any],
           let id = pi["id"] as? String,
           let scene = pi["scene"] as? String,
           let framing = pi["framing"] as? String {
            self.photoIntent = PhotoIntent(id: id, scene: scene, framing: framing)
        } else {
            self.photoIntent = nil
        }

        if let img = data["image"] as? [String: Any],
           let b64 = img["base64Image"] as? String,
           let mime = img["mimeType"] as? String,
           let iid = img["intentId"] as? String,
           let framing = img["framing"] as? String,
           let scene = img["scene"] as? String {
            self.image = ImagePayload(
                base64Image: b64,
                mimeType: mime,
                intentId: iid,
                framing: framing,
                scene: scene
            )
        } else {
            self.image = nil
        }

        self.imageFailed = (data["imageFailed"] as? Bool) ?? false

        self.errorCode = data["errorCode"] as? String
        self.errorMessage = data["errorMessage"] as? String
    }
}
