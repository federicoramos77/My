import Foundation
import OSLog

struct MockChatStreamer: ChatStreamer {
    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let bubbles = MockReplyComposer.compose(persona: personaSnapshot, history: history)
        return AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: .milliseconds(420))
                continuation.yield(.status(.thinking))
                continuation.yield(.claimed)
                // Mock the server's "model is thinking" delay; the view model
                // does the per-bubble pacing on top of this.
                try? await Task.sleep(for: .milliseconds(620))

                // Mock-side pacing for previews/tests; production pacing
                // lives in the cloud function.
                for text in bubbles {
                    if Task.isCancelled { break }
                    let delay = mockTypingDelay(forCharacters: text.count)
                    try? await Task.sleep(for: .seconds(delay))
                    if Task.isCancelled { break }
                    continuation.yield(.bubble(id: UUID().uuidString, text: text))
                }

                let responseId = "mock-\(UUID().uuidString.prefix(8))"
                continuation.yield(.done(responseId: responseId))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func replyState(turnId: String) async throws -> ReplyDocState {
        .missing
    }

    func clearReply(turnId: String) async throws {}

    func deleteReply(turnId: String) {}
}

private func mockTypingDelay(forCharacters count: Int) -> Double {
    let raw = ChatPlayback.typingBaseSeconds
        + Double(count) * ChatPlayback.typingPerCharacterSeconds
    let jittered = raw * Double.random(in: ChatPlayback.typingJitterRange)
    return min(max(jittered, ChatPlayback.typingMinSeconds), ChatPlayback.typingMaxSeconds)
}

enum MockReplyComposer {
    private static let starters: [String] = [
        "hmm",
        "ok so",
        "tbh",
        "wait",
        "okay"
    ]

    private static let bodies: [String] = [
        "that's actually kind of nice, did anything specific make today good?",
        "i was just thinking about you. what are you up to right now?",
        "lol that sounds like a vibe. tell me more",
        "i hear you. sometimes a slow morning is exactly what you need",
        "wait really? how did that even happen",
        "i love that. you always notice the small things",
        "fair fair. i'm with you on that one"
    ]

    /// Returns the persona's reply already split into individual bubbles.
    /// Sometimes returns 1 bubble, sometimes 2 — mirrors the real server's
    /// behaviour of occasionally double-texting.
    static func compose(persona: Persona?, history: [ChatMessage]) -> [String] {
        let last = history.last(where: { $0.role == .user })?.text ?? ""
        let starter = starters.randomElement() ?? "hey"
        let body: String
        if last.lowercased().contains("hi") || last.lowercased().contains("hey") {
            body = "hey! good to hear from you. how's the day treating you?"
        } else if last.lowercased().contains("how") {
            body = "i'm good — just thinking about random stuff. what about you?"
        } else if last.isEmpty {
            body = "missed you a little today, just wanted to say hi"
        } else {
            body = bodies.randomElement() ?? "tell me more about that"
        }
        if persona?.displayName != nil, Bool.random() {
            return [starter, body]
        }
        return [body]
    }
}
