import Foundation
import OSLog
@preconcurrency import PersonalFirebase

/// Real `ChatStreamer` — attaches a Firestore snapshot listener at
/// `users/{uid}/chatResponses/{userMessageId}` *before* invoking the `chat`
/// callable so per-bubble updates arrive in real time as the server paces
/// them. The doc key is the client-supplied userMessageId — both sides
/// agree on it without a kickoff round-trip. Bubbles, fact candidates, and
/// the optional photo intent arrive over the listener as the server writes
/// them.
///
/// Why a doc-driven transport: the server owns bubble pacing
/// (`typingDelayMs` in `chat.ts`), so a backgrounded app keeps receiving
/// updates that the listener picks up on resume. Per-bubble FCM pushes are
/// fired by the server when our `presence/main` doc says the user isn't
/// foreground, mirroring a real messenger.
///
/// Flow per turn:
/// 1. Yield `.status(.thinking)` immediately so the typing indicator turns
///    on while the kickoff is in flight.
/// 2. Attach a snapshot listener on
///    `users/{uid}/chatResponses/{userMessageId}` BEFORE invoking the
///    callable. The doc doesn't exist yet — Firestore replays nothing,
///    then fires on the server's first write.
/// 3. Call `chat` concurrently. The server creates the doc, writes bubble
///    updates one at a time with realistic typing delays, then flips
///    status to `"done"`. Each write fires the listener; we diff
///    `bubbles[]` (sorted by `sequence`) against what we've already
///    yielded and emit `.bubble` for each new entry.
/// 4. When `status == "done"`, yield user-fact + self-fact candidates and
///    (if present) `.photoIntent`. If a photo is expected the server
///    attaches the bytes in a follow-up `image: {...}` update on the same
///    doc; we wait for that update (or `imageFailed: true`) before yielding
///    `.done`. The HTTPS callable that used to fetch the photo is gone —
///    keeping it inside the chat function means bytes survive client
///    backgrounding because they ride a Firestore listener instead of an
///    open URLSession.
/// 5. Delete the response doc fire-and-forget. TTL on `expiresAt` is the
///    backstop for force-kill / network-drop cases. Daily-cap fast-path
///    failures (`{ ok: false, errorCode }`) are surfaced from the kickoff
///    return value — no doc is created in that case.
struct FirebaseChatStreamer: ChatStreamer {
    /// Matches the chat function's server-side `timeoutSeconds: 600`.
    /// Server-side bubble pacing means the callable can stay open for the
    /// full pacing window if delivery is slow.
    private static let chatTimeout: TimeInterval = 600

    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    guard let persona = personaSnapshot else {
                        throw ChatStreamerError.missingPersona
                    }

                    continuation.yield(.status(.thinking))

                    let uid = try await Self.currentUid()
                    let request = chatRequestDictionary(
                        userMessageId: userMessageId,
                        persona: persona,
                        history: Self.trimmedHistory(history),
                        memories: memories,
                        personaSelfFacts: personaSelfFacts,
                        lastMessageISO: lastMessageISO
                    )

                    // Attach the listener concurrently with the callable so
                    // per-bubble Firestore updates fire while the server is
                    // still pacing — the alternative (await callable, then
                    // attach) only ever sees the final `status: "done"`
                    // snapshot in one shot.
                    async let observeResult: Void = observeResponseDoc(
                        uid: uid,
                        responseId: userMessageId,
                        persona: persona,
                        continuation: continuation
                    )
                    async let kickoffResult: ChatKickoffDTO = callChat(request: request)

                    let kickoff = try await kickoffResult
                    if !kickoff.ok {
                        // Server-side fast-path failure (daily cap, etc.) —
                        // doc was never written, so observeResult is just
                        // waiting on a path that won't appear. Surfacing
                        // the error and returning cancels it at scope exit.
                        continuation.yield(.error(
                            code: kickoff.errorCode ?? "unknown",
                            message: kickoff.errorMessage ?? "Unknown error"
                        ))
                        continuation.finish()
                        return
                    }

                    try await observeResult
                } catch {
                    Log.chat.error("chat call failed: \(error.localizedDescription, privacy: .public)")
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Response-doc listener

    /// Attach a snapshot listener and translate doc updates into stream
    /// events. Returns when `status == "done"` (or `"error"`) is observed
    /// or the surrounding task is cancelled.
    private func observeResponseDoc(
        uid: String,
        responseId: String,
        persona: Persona,
        continuation: AsyncThrowingStream<StreamEvent, Error>.Continuation
    ) async throws {
        let docRef = Firestore.firestore()
            .document("users/\(uid)/chatResponses/\(responseId)")

        var emittedBubbleIds: Set<String> = []
        var photoIntentHandled = false
        var factsEmitted = false

        let snapshotStream = AsyncThrowingStream<ResponseDocSnapshot, Error> { inner in
            nonisolated(unsafe) let registration = docRef.addSnapshotListener { snap, err in
                if let err {
                    inner.finish(throwing: err)
                    return
                }
                guard let snap, snap.exists else { return }
                // Cached snapshots can replay an older state right after the
                // doc is created — let the server confirmation win so we
                // don't yield ghost bubbles.
                if snap.metadata.isFromCache { return }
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

        do {
            for try await snapshot in snapshotStream {
                if snapshot.status == "error" {
                    continuation.yield(.error(
                        code: snapshot.errorCode ?? "unknown",
                        message: snapshot.errorMessage ?? "Generation failed."
                    ))
                    continuation.finish()
                    deleteResponseDoc(docRef: docRef)
                    return
                }

                // Bubbles always arrive in `sequence` order on the wire, but
                // sort defensively in case the listener delivers an out-of-
                // order snapshot mid-update.
                let sorted = snapshot.bubbles.sorted { $0.sequence < $1.sequence }
                for bubble in sorted where !emittedBubbleIds.contains(bubble.id) {
                    emittedBubbleIds.insert(bubble.id)
                    continuation.yield(.bubble(
                        id: Self.canonicalBubbleId(bubble.id),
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
                            id: Self.canonicalBubbleId(image.intentId),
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

                continuation.yield(.done(responseId: responseId))
                continuation.finish()
                deleteResponseDoc(docRef: docRef)
                return
            }
        } catch {
            // Listener-level errors (Firestore SDK) bubble up as stream
            // failures so the consumer can surface a retry affordance.
            continuation.finish(throwing: error)
            deleteResponseDoc(docRef: docRef)
            throw error
        }
    }

    private func deleteResponseDoc(docRef: DocumentReference) {
        // Fire-and-forget; the TTL field is the backstop if this never
        // completes (force-kill, network drop).
        Task {
            do {
                try await docRef.delete()
            } catch {
                Log.chat.warning("Failed to delete chatResponse doc: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    // MARK: - Callable plumbing

    @MainActor
    private func callChat(request: [String: any Sendable]) async throws -> ChatKickoffDTO {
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
        if message.role == .user,
           let data = message.imageData,
           forwardImageBytes {
            return [
                "role": message.role.rawValue,
                "text": message.text,
                "imageBase64": data.base64EncodedString(),
                "imageMimeType": message.imageMimeType ?? ChatMessage.defaultImageMimeType,
            ]
        }
        return ["role": message.role.rawValue, "text": message.historyText]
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

// MARK: - Wire DTOs

/// Kickoff response from the `chat` callable. The bubbles no longer ride
/// here — they arrive on the response doc.
nonisolated private struct ChatKickoffDTO: Decodable, Sendable {
    let ok: Bool
    let responseId: String?
    let errorCode: String?
    let errorMessage: String?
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
