import Testing
import Foundation
@testable import My

struct ChatReducerTests {
    @Test func thinkingStatusEntersThinkingPhase() {
        var state = ChatStreamingState()
        state = ChatReducer.reduce(state, .status(.thinking))
        #expect(state.phase == .thinking)
        #expect(state.isStreamInFlight)
    }

    @Test func typingStatusOnIdleEntersEmptyTypingBuffer() {
        let state = ChatReducer.reduce(.init(), .status(.typing))
        #expect(state.phase == .typing(text: ""))
    }

    @Test func deltasAccumulate() {
        var state = ChatReducer.reduce(.init(), .status(.typing))
        state = ChatReducer.reduce(state, .delta("he"))
        state = ChatReducer.reduce(state, .delta("llo"))
        #expect(state.phase == .typing(text: "hello"))
    }

    @Test func doneCapturesIdsAndIdles() {
        var state = ChatReducer.reduce(.init(), .delta("hi"))
        state = ChatReducer.reduce(state, .done(assistantMessageId: "m1", responseId: "r1"))
        #expect(state.phase == .idle)
        #expect(state.assistantMessageId == "m1")
        #expect(state.responseId == "r1")
        #expect(!state.isStreamInFlight)
    }

    @Test func errorEntersErrorPhase() {
        let state = ChatReducer.reduce(.init(), .error(code: "x", message: "boom"))
        #expect(state.phase == .error(message: "boom"))
        #expect(!state.isStreamInFlight)
    }
}

struct StreamEventDecoderTests {
    @Test func parsesStatusChunk() {
        let json: [String: Any] = ["type": "status", "value": "thinking"]
        let event = StreamEvent(json: json)
        #expect(event == .status(.thinking))
    }

    @Test func parsesDeltaChunk() {
        let event = StreamEvent(json: ["type": "delta", "text": "hello"])
        #expect(event == .delta("hello"))
    }

    @Test func parsesDoneChunk() {
        let event = StreamEvent(json: [
            "type": "done",
            "assistantMessageId": "m42",
            "responseId": "r9"
        ])
        #expect(event == .done(assistantMessageId: "m42", responseId: "r9"))
    }

    @Test func parsesErrorWithDefaults() {
        let event = StreamEvent(json: ["type": "error"])
        #expect(event == .error(code: "unknown", message: "Unknown error"))
    }

    @Test func returnsNilForBadShape() {
        #expect(StreamEvent(json: ["type": "delta"]) == nil)
        #expect(StreamEvent(json: ["nope": 1]) == nil)
    }
}

struct PersonaCodableTests {
    @Test func roundTripPreservesFields() throws {
        let persona = Persona.preview
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(persona)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Persona.self, from: data)
        #expect(decoded.id == persona.id)
        #expect(decoded.displayName == persona.displayName)
        #expect(decoded.relationship == persona.relationship)
        #expect(decoded.personalityTraits == persona.personalityTraits)
    }
}

struct PersonaInputValidationTests {
    @Test func incompleteInputIsInvalid() {
        let input = PersonaInput()
        #expect(!input.isValid)
    }

    @Test func fullyFilledInputIsValid() {
        let input = PersonaInput()
        input.ageConfirmed = true
        input.displayName = "Alex"
        input.age = 27
        input.personalityTraits = ["warm", "witty"]
        input.interests = ["coffee", "music"]
        input.appearancePrompt = "Brown hair, kind eyes."
        #expect(input.isValid)
    }
}

struct MockReplyChunkingTests {
    @Test func chunkerCoversFullText() {
        let text = "hi there, how are you?"
        let chunks = MockReplyComposer.chunked(text)
        let joined = chunks.map(\.text).joined()
        #expect(joined == text)
    }

    @Test func punctuationProducesLongerDelays() {
        let text = "ok."
        let chunks = MockReplyComposer.chunked(text)
        let punctChunks = chunks.filter { $0.text.last == "." }
        #expect(!punctChunks.isEmpty)
        for c in punctChunks {
            #expect(c.delayMs >= 220)
        }
    }
}

@MainActor
struct ChatStoreTests {
    @Test func roundTripPreservesFields() throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        let original = ChatMessage(
            id: "m1",
            role: .assistant,
            text: "hey",
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            clientCreatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            status: .sent,
            meta: ChatMessage.Meta(kind: "proactive", responseId: "r-1")
        )
        try store.upsert(original)
        let loaded = try store.loadAll()
        #expect(loaded.count == 1)
        let m = try #require(loaded.first)
        #expect(m.id == original.id)
        #expect(m.role == .assistant)
        #expect(m.text == "hey")
        #expect(m.status == .sent)
        #expect(m.meta?.kind == "proactive")
        #expect(m.meta?.responseId == "r-1")
    }

    @Test func upsertReplacesExistingRow() throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        let draft = ChatMessage.userDraft(text: "hi")
        try store.upsert(draft)
        try store.updateText(id: draft.id, text: "hello!")
        try store.updateStatus(id: draft.id, status: .sent)
        let loaded = try store.loadAll()
        #expect(loaded.count == 1)
        let m = try #require(loaded.first)
        #expect(m.text == "hello!")
        #expect(m.status == .sent)
    }

    @Test func deleteAllClearsStore() throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        try store.upsert(ChatMessage.userDraft(text: "one"))
        try store.upsert(ChatMessage.userDraft(text: "two"))
        try store.deleteAll()
        #expect(try store.loadAll().isEmpty)
    }

    @Test func loadAllReturnsAscendingByCreatedAt() throws {
        let store = ChatStore(container: ChatStore.makeInMemoryContainer())
        let now = Date()
        let earlier = ChatMessage(
            id: "a",
            role: .user,
            text: "first",
            createdAt: now.addingTimeInterval(-60),
            clientCreatedAt: now.addingTimeInterval(-60),
            status: .sent,
            meta: nil
        )
        let later = ChatMessage(
            id: "b",
            role: .assistant,
            text: "second",
            createdAt: now,
            clientCreatedAt: now,
            status: .sent,
            meta: nil
        )
        // Insert out of order to confirm sort.
        try store.upsert(later)
        try store.upsert(earlier)
        let loaded = try store.loadAll()
        #expect(loaded.map(\.id) == ["a", "b"])
    }
}
