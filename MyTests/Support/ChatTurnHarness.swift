import Foundation
import Synchronization
@testable import My

/// Scripted `ChatStreamer`: each kickoff / attach plays the next script
/// (the last one repeats) and every call is recorded for assertions.
final class TurnScriptStreamer: ChatStreamer, @unchecked Sendable {
    enum Script {
        case events([StreamEvent])
        case eventsThenThrow([StreamEvent], any Error)
        /// Yields its events, then stays open until `releaseHang(with:)` or
        /// until the consumer cancels.
        case hang([StreamEvent])

        static func reply(_ texts: [String]) -> Script {
            .events([.claimed] + texts.map { .bubble(id: UUID().uuidString, text: $0) } + [.done(responseId: "r")])
        }
    }

    typealias Kickoff = (turnId: String, history: [ChatMessage], lastMessageISO: String?)

    private struct State {
        var kickoffScripts: [Script] = [.reply(["hey"])]
        var attachScripts: [Script] = [.reply(["hey"])]
        var states: [String: ReplyDocState] = [:]
        var replyStateError: (any Error)?
        var kickoffs: [Kickoff] = []
        var attaches: [String] = []
        var deletes: [String] = []
        var clears: [String] = []
        var hanging: [AsyncThrowingStream<StreamEvent, Error>.Continuation] = []
    }

    private let state = Mutex(State())

    var kickoffScripts: [Script] {
        get { state.withLock { $0.kickoffScripts } }
        set { state.withLock { $0.kickoffScripts = newValue } }
    }

    var attachScripts: [Script] {
        get { state.withLock { $0.attachScripts } }
        set { state.withLock { $0.attachScripts = newValue } }
    }

    var states: [String: ReplyDocState] {
        get { state.withLock { $0.states } }
        set { state.withLock { $0.states = newValue } }
    }

    var replyStateError: (any Error)? {
        get { state.withLock { $0.replyStateError } }
        set { state.withLock { $0.replyStateError = newValue } }
    }

    var kickoffs: [Kickoff] { state.withLock { $0.kickoffs } }
    var attaches: [String] { state.withLock { $0.attaches } }
    var deletes: [String] { state.withLock { $0.deletes } }
    var clears: [String] { state.withLock { $0.clears } }

    func streamAssistantReply(
        userMessageId: String,
        personaSnapshot: Persona?,
        history: [ChatMessage],
        memories: [String],
        personaSelfFacts: [String],
        lastMessageISO: String?
    ) -> AsyncThrowingStream<StreamEvent, Error> {
        let script = state.withLock { state in
            state.kickoffs.append((userMessageId, history, lastMessageISO))
            return Self.script(at: state.kickoffs.count - 1, in: state.kickoffScripts)
        }
        return play(script)
    }

    func attachToReply(turnId: String) -> AsyncThrowingStream<StreamEvent, Error> {
        let script = state.withLock { state in
            state.attaches.append(turnId)
            return Self.script(at: state.attaches.count - 1, in: state.attachScripts)
        }
        return play(script)
    }

    func replyState(turnId: String) async throws -> ReplyDocState {
        let (error, docState) = state.withLock { ($0.replyStateError, $0.states[turnId] ?? .missing) }
        if let error { throw error }
        return docState
    }

    func clearReply(turnId: String) async throws {
        state.withLock { state in
            state.clears.append(turnId)
            state.states[turnId] = nil
        }
    }

    func deleteReply(turnId: String) {
        state.withLock { $0.deletes.append(turnId) }
    }

    func releaseHang(with events: [StreamEvent]) {
        let hanging = state.withLock { state in
            defer { state.hanging = [] }
            return state.hanging
        }
        for continuation in hanging {
            events.forEach { continuation.yield($0) }
            continuation.finish()
        }
    }

    private static func script(at index: Int, in scripts: [Script]) -> Script {
        guard let last = scripts.last else { return .events([]) }
        return index < scripts.count ? scripts[index] : last
    }

    private func play(_ script: Script) -> AsyncThrowingStream<StreamEvent, Error> {
        let (stream, continuation) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        switch script {
        case .events(let events):
            events.forEach { continuation.yield($0) }
            continuation.finish()
        case .eventsThenThrow(let events, let error):
            events.forEach { continuation.yield($0) }
            continuation.finish(throwing: error)
        case .hang(let events):
            events.forEach { continuation.yield($0) }
            state.withLock { $0.hanging.append(continuation) }
        }
        return stream
    }
}

@MainActor
final class StubModeration: ModerationChecking {
    var results: [Result<Void, any Error>] = [.success(())]
    var delay: Double?
    private(set) var checkCount = 0

    func check(_ text: String) async throws {
        let index = min(checkCount, results.count - 1)
        checkCount += 1
        if let delay {
            try await Task.sleep(for: .seconds(delay))
        }
        try results[index].get()
    }
}

@MainActor
final class StubComposer: ComposerActivity {
    var lastComposerActivityAt: Date = .distantPast
    var hasPendingComposerDraft = false
    var isComposingPhoto = false
}

typealias TurnHarness = (
    coordinator: ChatTurnCoordinator,
    chat: ChatRepository,
    persona: PersonaRepository,
    streamer: TurnScriptStreamer,
    moderation: StubModeration,
    composer: StubComposer
)

@MainActor
func makeTurnHarness(
    timing: ChatTurnTiming = .immediate,
    seed: [ChatMessage] = [],
    consent: Bool = true,
    launchRecovered: Bool = true
) -> TurnHarness {
    let container = ChatStore.makeInMemoryContainer()
    let store = ChatStore(container: container)
    let memories = MemoryRepository(store: MemoryStore(container: container))
    let personaSelfFacts = PersonaSelfFactRepository(store: PersonaSelfFactStore(container: container))
    let streamer = TurnScriptStreamer()
    let chat = ChatRepository(
        store: store,
        streamer: streamer,
        memories: memories,
        personaSelfFacts: personaSelfFacts
    )
    for message in seed {
        try? store.upsert(message)
    }
    chat.setForPreview(seed.sorted { $0.createdAt < $1.createdAt })

    let persona = PersonaRepository(store: PersonaStore(container: container))
    persona.setForPreview(.preview)

    let moderation = StubModeration()
    let composer = StubComposer()
    let coordinator = ChatTurnCoordinator(
        chat: chat,
        persona: persona,
        memories: memories,
        personaSelfFacts: personaSelfFacts,
        moderation: moderation,
        timing: timing,
        isConsentGranted: { consent }
    )
    coordinator.composer = composer
    if launchRecovered {
        coordinator.markLaunchRecovered()
    }
    return (coordinator, chat, persona, streamer, moderation, composer)
}

@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: @MainActor () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
