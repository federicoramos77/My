import Foundation
import OSLog
import PersonalFirebase

/// Real `ChatStreamer` — invokes the `chat` and (when needed)
/// `generateChatPhoto` callables and synthesizes the same `StreamEvent`
/// sequence the consumer used to receive over a streaming callable. The
/// move away from streaming kills a class of "Unexpected format for
/// streamed response" SDK errors and makes each call independently
/// retryable. ChatViewModel's reducer is unchanged.
///
/// Flow per turn:
/// 1. Yield `.status(.thinking)` immediately (consumer flips on the
///    typing indicator while the round trip is in flight).
/// 2. Call `chat` → returns bubbles, optional photo intent + scene,
///    user-fact + persona self-fact candidates, and a responseId.
/// 3. Yield each bubble back-to-back (consumer paces them locally).
/// 4. If a photo is wanted, yield `.photoIntent` (consumer flips to
///    "sending photo…"), then call `generateChatPhoto` and yield the
///    bytes — or `.photoFailed` if it errored.
/// 5. Yield user-fact and self-fact candidates then `.done`.
struct FirebaseChatStreamer: ChatStreamer {
    private static let maxHistory = 40
    /// Matches the chat function's server-side `timeoutSeconds: 120`.
    /// Default callable timeout (~70s) isn't enough for cold start +
    /// model generation.
    private static let chatTimeout: TimeInterval = 150
    /// Matches the photo function's server-side `timeoutSeconds: 300`.
    private static let photoTimeout: TimeInterval = 300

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

                    let request = chatRequestDictionary(
                        userMessageId: userMessageId,
                        persona: persona,
                        history: history.suffix(Self.maxHistory),
                        memories: memories,
                        personaSelfFacts: personaSelfFacts,
                        lastMessageISO: lastMessageISO
                    )
                    let chatResponse = try await callChat(request: request)
                    if !chatResponse.ok {
                        continuation.yield(.error(
                            code: chatResponse.errorCode ?? "unknown",
                            message: chatResponse.errorMessage ?? "Unknown error"
                        ))
                        continuation.finish()
                        return
                    }

                    for bubble in chatResponse.bubbles {
                        continuation.yield(.bubble(id: bubble.id, text: bubble.text.chatSafe))
                    }

                    if let intent = chatResponse.photoIntent {
                        let framing = PhotoFraming(rawValue: intent.framing) ?? .selfie
                        continuation.yield(.photoIntent(id: intent.id, framing: framing))
                        do {
                            let photo = try await callGenerateChatPhoto(
                                scene: intent.scene,
                                intentId: intent.id,
                                persona: persona,
                                framing: framing
                            )
                            if photo.ok, let b64 = photo.base64Image, let mime = photo.mimeType {
                                continuation.yield(.photo(
                                    id: intent.id,
                                    base64: b64,
                                    mimeType: mime,
                                    scene: intent.scene,
                                    framing: framing
                                ))
                            } else {
                                continuation.yield(.photoFailed(id: intent.id))
                            }
                        } catch {
                            Log.chat.error("generateChatPhoto threw: \(error.localizedDescription, privacy: .public)")
                            continuation.yield(.photoFailed(id: intent.id))
                        }
                    }

                    for candidate in chatResponse.userFactCandidates {
                        continuation.yield(.userFactCandidate(
                            text: candidate.text,
                            importance: candidate.importance
                        ))
                    }

                    for candidate in chatResponse.selfFactCandidates {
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

                    continuation.yield(.done(responseId: chatResponse.responseId))
                    continuation.finish()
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

    // MARK: - Callable plumbing

    @MainActor
    private func callChat(request: [String: any Sendable]) async throws -> ChatResponseDTO {
        try await Self.ensureSignedIn()
        let callable = Functions.functions().httpsCallable("chat")
        callable.timeoutInterval = Self.chatTimeout
        let result = try await callable.call(request)
        return try Self.decode(result.data, as: ChatResponseDTO.self)
    }

    @MainActor
    private func callGenerateChatPhoto(
        scene: String,
        intentId: String,
        persona: Persona,
        framing: PhotoFraming
    ) async throws -> GenerateChatPhotoResponseDTO {
        try await Self.ensureSignedIn()
        let callable = Functions.functions().httpsCallable("generateChatPhoto")
        callable.timeoutInterval = Self.photoTimeout
        let body: [String: any Sendable] = [
            "scene": scene,
            "intentId": intentId,
            "persona": personaContextDictionary(persona),
            "framing": framing.rawValue,
        ]
        let result = try await callable.call(body)
        return try Self.decode(result.data, as: GenerateChatPhotoResponseDTO.self)
    }

    private static func ensureSignedIn() async throws {
        if Auth.auth().currentUser == nil {
            _ = try await Auth.auth().signInAnonymously()
        }
    }

    private static func decode<T: Decodable>(_ raw: Any?, as: T.Type) throws -> T {
        guard let dict = raw as? [String: any Sendable] else {
            throw ChatStreamerError.invalidResponse
        }
        let data = try JSONSerialization.data(withJSONObject: dict)
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Request payload builders

    private func chatRequestDictionary(
        userMessageId: String,
        persona: Persona,
        history: ArraySlice<ChatMessage>,
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> [String: any Sendable] {
        let entries = Array(history)
        let lastIndex = entries.indices.last
        let mapped: [[String: any Sendable]] = entries.enumerated().map { idx, msg in
            historyEntry(msg, isLast: idx == lastIndex)
        }
        var dict: [String: any Sendable] = [
            "userMessageId": userMessageId,
            "persona": personaContextDictionary(persona),
            "history": mapped,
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

    /// Past photos collapse to a text tag so the persona retains memory of
    /// where it was (without it: "I'm at a coffee shop" → "where are you?" →
    /// "I'm in my kitchen", because the photo's setting was never in the
    /// transcript). Only the latest user photo forwards bytes inline so the
    /// payload stays bounded across turns.
    private func historyEntry(
        _ message: ChatMessage,
        isLast: Bool
    ) -> [String: any Sendable] {
        if message.role == .assistant, message.imageData != nil {
            let combined = combineWithPlaceholder(message.text, placeholder: photoPlaceholder(scene: message.imageScene))
            return ["role": message.role.rawValue, "text": combined]
        }
        if message.role == .user, let data = message.imageData {
            if isLast {
                return [
                    "role": message.role.rawValue,
                    "text": message.text,
                    "imageBase64": data.base64EncodedString(),
                    "imageMimeType": message.imageMimeType ?? ChatMessage.defaultImageMimeType,
                ]
            }
            let combined = combineWithPlaceholder(message.text, placeholder: photoPlaceholder(scene: nil))
            return ["role": message.role.rawValue, "text": combined]
        }
        return ["role": message.role.rawValue, "text": message.text]
    }

    private func photoPlaceholder(scene: String?) -> String {
        let trimmed = scene?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "[I sent a photo]" : "[I sent a photo: \(trimmed)]"
    }

    private func combineWithPlaceholder(_ text: String, placeholder: String) -> String {
        text.isEmpty ? placeholder : "\(text)\n\(placeholder)"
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

    var errorDescription: String? {
        switch self {
        case .missingPersona: "Persona isn't loaded yet — try again in a moment."
        case .invalidResponse: "The server replied with an unexpected payload."
        }
    }
}

// MARK: - Wire DTOs

nonisolated private struct ChatResponseDTO: Decodable, Sendable {
    let ok: Bool
    let bubbles: [BubbleDTO]
    let photoIntent: PhotoIntentDTO?
    let userFactCandidates: [UserFactCandidateDTO]
    let selfFactCandidates: [SelfFactCandidateDTO]
    let responseId: String
    let errorCode: String?
    let errorMessage: String?
}

nonisolated private struct BubbleDTO: Decodable, Sendable {
    let id: String
    let text: String
}

nonisolated private struct PhotoIntentDTO: Decodable, Sendable {
    let id: String
    let scene: String
    let framing: String
}

nonisolated private struct UserFactCandidateDTO: Decodable, Sendable {
    let text: String
    let importance: Double
}

nonisolated private struct SelfFactCandidateDTO: Decodable, Sendable {
    let text: String
    /// Raw `SelfFactKind`; decoded into the typed enum at yield time so a
    /// future server-side kind doesn't crash the client.
    let kind: String
    let importance: Double
}

nonisolated private struct GenerateChatPhotoResponseDTO: Decodable, Sendable {
    let ok: Bool
    let base64Image: String?
    let mimeType: String?
    let errorCode: String?
}
