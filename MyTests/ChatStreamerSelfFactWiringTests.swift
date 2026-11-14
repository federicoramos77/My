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
    /// Captures what `ChatRepository` forwarded. Filled at call time on the
    /// calling actor.
    let observed: Observed

    final class Observed: @unchecked Sendable {
        var userMessageId: String?
        var memories: [String] = []
        var personaSelfFacts: [String] = []
        var historyIds: [String] = []
        var lastMessageISO: String?
        var attaches: [String] = []
        var stateQueries: [String] = []
        var deletes: [String] = []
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
        observed.userMessageId = userMessageId
        observed.memories = memories
        observed.personaSelfFacts = personaSelfFacts
        observed.historyIds = history.map(\.id)
        observed.lastMessageISO = lastMessageISO
        return scripted()
    }

    func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error> {
        observed.attaches.append(turnId)
        return scripted()
    }

    func replyState(turnId: String) async throws -> ReplyDocState {
        observed.stateQueries.append(turnId)
        return .live
    }

    func clearReply(turnId: String) async throws {}

    func deleteReply(turnId: String) {
        observed.deletes.append(turnId)
    }

    private func scripted() -> AsyncThrowingStream<StreamEvent, Error> {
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
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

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

        func seed(
            _ id: String,
            _ role: ChatMessage.Role = .user,
            _ status: ChatMessage.Status = .queued,
            at offset: TimeInterval
        ) {
            let date = ChatStreamerSelfFactWiringTests.t0.addingTimeInterval(offset)
            chatRepo.append(ChatMessage(
                id: id,
                role: role,
                text: id,
                createdAt: date,
                clientCreatedAt: date,
                status: status,
                meta: nil
            ))
        }

        func pendingTurn() throws -> ChatTurn {
            try #require(ChatTurn.pending(in: chatRepo.messages))
        }
    }

    @Test func selfFactCandidatesPersistedInRepository() async throws {
        let events: [StreamEvent] = [
            .status(.thinking),
            .claimed,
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
        harness.seed("u1", at: 0)
        let turn = try harness.pendingTurn()

        var collected: [StreamEvent] = []
        for try await ev in harness.chatRepo.streamReply(for: turn, persona: Persona.preview) {
            collected.append(ev)
            switch ev {
            case .selfFactCandidate(let text, let kind, let importance):
                _ = harness.selfFactRepo.add(
                    text: text,
                    kind: kind,
                    importance: importance,
                    personaId: Persona.preview.id,
                    turnId: turn.id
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
        harness.seed("u2", at: 0)

        for try await ev in harness.chatRepo.streamReply(for: try harness.pendingTurn(), persona: Persona.preview) {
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
        harness.seed("u3", at: 0)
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

        for try await _ in harness.chatRepo.streamReply(for: try harness.pendingTurn(), persona: Persona.preview) {}

        #expect(harness.streamer.observed.personaSelfFacts.count == 2)
        #expect(harness.streamer.observed.personaSelfFacts.contains("Lives near the Alfama in Lisbon."))
    }

    @Test func streamReplySendsTheTurnHistoryAndLastReply() async throws {
        let harness = Harness(events: [.done(responseId: "r4")])
        harness.seed("old", .user, .sent, at: 0)
        harness.seed("reply", .assistant, .sent, at: 10)
        harness.seed("A", .user, .queued, at: 20)
        harness.seed("stuck", .user, .checking, at: 25)
        harness.seed("B", .user, .queued, at: 30)
        harness.seed("proactive", .assistant, .sent, at: 40)
        let turn = try harness.pendingTurn()

        for try await _ in harness.chatRepo.streamReply(for: turn, persona: Persona.preview) {}

        let observed = harness.streamer.observed
        #expect(observed.userMessageId == "B")
        #expect(observed.historyIds == ["old", "reply", "A", "B"])
        #expect(observed.lastMessageISO != nil)
        #expect(observed.lastMessageISO == ChatTurn.lastReplyISO(before: turn, in: harness.chatRepo.messages))
    }

    @Test func transportForwardsAttachStateAndDelete() async throws {
        let harness = Harness(events: [.claimed, .done(responseId: "t9")])

        var attached: [StreamEvent] = []
        for try await event in harness.chatRepo.attachReply(turnId: "t9") {
            attached.append(event)
        }
        let state = try await harness.chatRepo.replyState(turnId: "t9")
        harness.chatRepo.deleteReply(turnId: "t9")

        #expect(attached == [.claimed, .done(responseId: "t9")])
        #expect(state == .live)
        #expect(harness.streamer.observed.attaches == ["t9"])
        #expect(harness.streamer.observed.stateQueries == ["t9"])
        #expect(harness.streamer.observed.deletes == ["t9"])
    }
}
