import Foundation
import OSLog

struct MockChatStreamer: ChatStreamer {
    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage]
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let reply = MockReplyComposer.compose(persona: personaSnapshot, history: history)
        return AsyncThrowingStream { continuation in
            let task = Task {
                try? await Task.sleep(for: .milliseconds(420))
                continuation.yield(.status(.thinking))
                try? await Task.sleep(for: .milliseconds(620))
                continuation.yield(.status(.typing))
                try? await Task.sleep(for: .milliseconds(160))

                let chunks = MockReplyComposer.chunked(reply)
                for chunk in chunks {
                    if Task.isCancelled { break }
                    continuation.yield(.delta(chunk.text))
                    try? await Task.sleep(for: .milliseconds(chunk.delayMs))
                }

                let id = UUID().uuidString
                let responseId = "mock-\(UUID().uuidString.prefix(8))"
                continuation.yield(.done(assistantMessageId: id, responseId: responseId))
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }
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

    static func compose(persona: Persona?, history: [ChatMessage]) -> String {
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
            return "\(starter), \(body)"
        }
        return body
    }

    struct Chunk: Sendable, Equatable {
        let text: String
        let delayMs: Int
    }

    /// Splits a reply into 1–3 character chunks with realistic pacing.
    /// Punctuation produces longer pauses to mimic human typing.
    static func chunked(_ text: String) -> [Chunk] {
        var chunks: [Chunk] = []
        var buffer = ""
        for ch in text {
            buffer.append(ch)
            let isPunct = ".!?,".contains(ch)
            let isSpace = ch == " "
            let shouldFlush = buffer.count >= Int.random(in: 1...3) || isPunct || isSpace
            if shouldFlush {
                let delay: Int
                if isPunct {
                    delay = Int.random(in: 220...380)
                } else if isSpace {
                    delay = Int.random(in: 60...140)
                } else {
                    delay = Int.random(in: 30...75)
                }
                chunks.append(Chunk(text: buffer, delayMs: delay))
                buffer = ""
            }
        }
        if !buffer.isEmpty {
            chunks.append(Chunk(text: buffer, delayMs: 50))
        }
        return chunks
    }
}
