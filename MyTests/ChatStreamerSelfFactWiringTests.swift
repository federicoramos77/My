import Foundation
import SwiftData
import Testing
@testable import My

/// In-memory `ChatStreamer` whose only job is to emit a scripted sequence
/// of events. Lets the wiring test assert that `ChatRepository` /
/// `PersonaSelfFactRepository` reach each other end-to-end without
/// touching Firebase or the real callable.
private struct ScriptedChatStreamer: ChatStreamer {
    let events: [StreamEvent]
    /// Captures what `ChatRepository.streamAssistantReply` forwarded.
    /// Filled at call time on the calling actor.
    let observed: Observed

    final class Observed: @unchecked Sendable {
        var memories: [String] = []
        var personaSelfFacts: [String] = []
        var historyCount: Int = 0
        var lastMessageISO: String?
    }

    init(events: [StreamEvent]) {
        self.events = events
        self.observed = Observed()
    }

    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        observed.memories = memories
        observed.personaSelfFacts = personaSelfFacts
        observed.historyCount = history.count
        observed.lastMessageISO = lastMessageISO
        let captured = events
        return AsyncThrowingStream { continuation in
            for event in captured {
                continuation.yield(event)
            }
            continuation.finish()
        }
    }
}

@MainActor
struct ChatStreamerSelfFactWiringTests {
    @MainActor
    private struct Harness {
        let container: ModelContainer
        let memoryRepo: MemoryRepository
        let selfFactRepo: PersonaSelfFactRepository
        let chatRepo: ChatRepository
        let streamer: ScriptedChatStreamer

        init(events: [StreamEvent]) {
            self.container = ChatStore.makeInMemoryContainer()
            let chatStore = ChatStore(container: container)
            let memStore = MemoryStore(container: container)
            let selfStore = PersonaSelfFactStore(container: container)
            self.memoryRepo = MemoryRepository(store: memStore)
            self.selfFactRepo = PersonaSelfFactRepository(store: selfStore)
            self.streamer = ScriptedChatStreamer(events: events)
            self.chatRepo = ChatRepository(
                store: chatStore,
                streamer: streamer,
                memories: memoryRepo,
                personaSelfFacts: selfFactRepo
            )
        }
    }

    @Test func selfFactCandidatesPersistedInRepository() async throws {
        let events: [StreamEvent] = [
            .status(.thinking),
            .bubble(id: "b1", text: "hey"),
            .selfFactCandidate(
                text: "My mom's name is Inês.",
                kind: .identity,
                importance: 0.9
            ),
            .selfFactCandidate(
                text: "I always order black coffee.",
                kind: .preference,
                importance: 0.6
            ),
            .done(responseId: "r1"),
        ]
        let harness = Harness(events: events)

        var collected: [StreamEvent] = []
        for try await ev in harness.chatRepo.streamAssistantReply(
            userMessageId: "u1",
            persona: Persona.preview
        ) {
            collected.append(ev)
            switch ev {
            case .selfFactCandidate(let text, let kind, let importance):
                _ = harness.selfFactRepo.add(
                    text: text,
                    kind: kind,
                    importance: importance,
                    personaId: Persona.preview.id,
                    turnId: "u1"
                )
            default: break
            }
        }

        #expect(collected.contains { event in
            if case .selfFactCandidate = event { return true }
            return false
        })
        #expect(harness.selfFactRepo.facts.count == 2)
        let identityFact = harness.selfFactRepo.facts.first { $0.kind == .identity }
        #expect(identityFact?.text == "My mom's name is Inês.")
    }

    @Test func userFactCandidatesRouteToMemoryRepository() async throws {
        let events: [StreamEvent] = [
            .status(.thinking),
            .userFactCandidate(text: "Has a dog named Maple", importance: 0.85),
            .done(responseId: "r2"),
        ]
        let harness = Harness(events: events)

        for try await ev in harness.chatRepo.streamAssistantReply(
            userMessageId: "u2",
            persona: Persona.preview
        ) {
            if case .userFactCandidate(let text, let importance) = ev {
                harness.memoryRepo.addAutoCandidate(
                    text: text,
                    importance: importance,
                    personaId: Persona.preview.id
                )
            }
        }
        #expect(harness.memoryRepo.memories.count == 1)
        #expect(harness.memoryRepo.memories.first?.text == "Has a dog named Maple")
    }

    @Test func personaSelfFactsPropagatedToStreamer() async throws {
        let harness = Harness(events: [.done(responseId: "r3")])
        _ = harness.selfFactRepo.add(
            text: "Lives near the Alfama in Lisbon.",
            kind: .identity,
            importance: 0.9,
            personaId: Persona.preview.id
        )
        _ = harness.selfFactRepo.add(
            text: "Trying to learn piano lately.",
            kind: .ongoing,
            importance: 0.5,
            personaId: Persona.preview.id
        )

        for try await _ in harness.chatRepo.streamAssistantReply(
            userMessageId: "u3",
            persona: Persona.preview
        ) {}

        #expect(harness.streamer.observed.personaSelfFacts.count == 2)
        #expect(harness.streamer.observed.personaSelfFacts.contains("Lives near the Alfama in Lisbon."))
    }
}
