import Foundation
import PersonalFirebase
import Testing
@testable import My

@MainActor
struct ChatKickoffRaceTests {
    private struct Outcome {
        var events: [StreamEvent]
        var error: Error?
    }

    private static let grace: Duration = .milliseconds(100)

    /// `nil` means the stream neither finished nor threw within `timeout`.
    private func collect(
        _ stream: AsyncThrowingStream<StreamEvent, Error>,
        timeout: Duration = .seconds(2),
        onEvent: @escaping @Sendable (StreamEvent) -> Void = { _ in }
    ) async -> Outcome? {
        await withTaskGroup(of: Outcome?.self) { group in
            group.addTask {
                var events: [StreamEvent] = []
                do {
                    for try await event in stream {
                        events.append(event)
                        onEvent(event)
                    }
                    return Outcome(events: events, error: nil)
                } catch {
                    return Outcome(events: events, error: error)
                }
            }
            group.addTask {
                try? await Task.sleep(for: timeout)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    @Test func callableErrorAfterClaimIsIgnored() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let (claimSeen, claimSeenFeed) = AsyncStream<Void>.makeStream()
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                for await _ in claimSeen { break }
                throw URLError(.timedOut)
            },
            handoffGrace: Self.grace
        )
        docFeed.yield(.claimed)

        let result = await collect(stream) { event in
            guard case .claimed = event else { return }
            claimSeenFeed.yield()
            Task {
                // Longer than the grace: a wrongly armed handoff timer would fire first.
                try? await Task.sleep(for: .milliseconds(250))
                docFeed.yield(.bubble(id: "b1", text: "hey"))
                docFeed.yield(.done(responseId: "t1"))
                docFeed.finish()
            }
        }

        let outcome = try #require(result)
        #expect(outcome.events == [.claimed, .bubble(id: "b1", text: "hey"), .done(responseId: "t1")])
        #expect(outcome.error == nil)
    }

    @Test func callableErrorWithoutClaimThrowsHandoff() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let started = ContinuousClock.now
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: { throw NSError(domain: FunctionsErrorDomain, code: 14) },
            handoffGrace: Self.grace
        )

        let result = await collect(stream)
        let elapsed = ContinuousClock.now - started

        let outcome = try #require(result)
        #expect(outcome.events.isEmpty)
        let handoff = try #require(outcome.error as? ChatHandoffError)
        #expect((handoff.underlying as NSError).domain == FunctionsErrorDomain)
        #expect((handoff.underlying as NSError).code == 14)
        #expect(elapsed >= Self.grace)
        #expect(elapsed < .seconds(1))
        docFeed.finish()
    }

    @Test func claimInsideGraceRescuesTheTurn() async throws {
        let grace: Duration = .milliseconds(500)
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let (kickoffFailed, kickoffFailedFeed) = AsyncStream<Void>.makeStream()
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                kickoffFailedFeed.yield()
                throw NSError(domain: FunctionsErrorDomain, code: 14)
            },
            handoffGrace: grace
        )
        Task.detached {
            for await _ in kickoffFailed { break }
            try? await Task.sleep(for: .milliseconds(50))
            docFeed.yield(.claimed)
            // Outlives the grace: a timer the claim failed to cancel would fire first.
            try? await Task.sleep(for: .milliseconds(600))
            docFeed.yield(.bubble(id: "b1", text: "sorry, here"))
            docFeed.yield(.done(responseId: "t1"))
            docFeed.finish()
        }

        let outcome = try #require(await collect(stream))

        #expect(outcome.events == [.claimed, .bubble(id: "b1", text: "sorry, here"), .done(responseId: "t1")])
        #expect(outcome.error == nil)
    }

    @Test func okFalseYieldsReplyError() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                ChatKickoffDTO(ok: false, errorCode: "daily_message_limit", errorMessage: "Daily limit reached.")
            },
            handoffGrace: Self.grace
        )

        let outcome = try #require(await collect(stream))

        #expect(outcome.events.count == 1)
        guard case .error(let code, _) = outcome.events.first else {
            Issue.record("expected a single .error event, got \(outcome.events)")
            return
        }
        #expect(code == "daily_message_limit")
        #expect(outcome.error == nil)
        docFeed.finish()
    }

    @Test func alreadyClaimedKeepsObserving() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let (kickoffCalled, kickoffCalledFeed) = AsyncStream<Void>.makeStream()
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                kickoffCalledFeed.yield()
                return ChatKickoffDTO(ok: true, responseId: "t1", alreadyClaimed: true)
            },
            handoffGrace: Self.grace
        )
        Task {
            for await _ in kickoffCalled { break }
            try? await Task.sleep(for: .milliseconds(50))
            docFeed.yield(.claimed)
            docFeed.yield(.done(responseId: "t1"))
            docFeed.finish()
        }

        let outcome = try #require(await collect(stream))

        #expect(outcome.events == [.claimed, .done(responseId: "t1")])
        #expect(outcome.error == nil)
    }

    @Test func docErrorAfterClaimPropagates() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                try await Task.sleep(for: .seconds(10))
                return ChatKickoffDTO(ok: true)
            },
            handoffGrace: Self.grace
        )
        docFeed.yield(.claimed)
        docFeed.finish(throwing: URLError(.networkConnectionLost))

        let outcome = try #require(await collect(stream))

        #expect(outcome.events == [.claimed])
        #expect((outcome.error as? URLError)?.code == .networkConnectionLost)
    }

    @Test func cancellingTheConsumerStopsKickoffAndDoc() async throws {
        let (doc, docFeed) = AsyncThrowingStream<StreamEvent, Error>.makeStream()
        let (docEnded, docEndedFeed) = AsyncStream<Void>.makeStream()
        let (kickoffEnded, kickoffEndedFeed) = AsyncStream<Void>.makeStream()
        docFeed.onTermination = { _ in docEndedFeed.yield() }
        let stream = FirebaseChatStreamer.authoritativeStream(
            doc: doc,
            kickoff: {
                defer { kickoffEndedFeed.yield() }
                try await Task.sleep(for: .seconds(10))
                return ChatKickoffDTO(ok: true)
            },
            handoffGrace: Self.grace
        )
        docFeed.yield(.claimed)

        let consumer = Task {
            for try await _ in stream {}
        }
        try await Task.sleep(for: .milliseconds(50))
        consumer.cancel()

        let docStopped = await withTimeoutOrNil(.seconds(1)) {
            for await _ in docEnded { return true }
            return false
        }
        let kickoffStopped = await withTimeoutOrNil(.seconds(1)) {
            for await _ in kickoffEnded { return true }
            return false
        }
        #expect(docStopped == true)
        #expect(kickoffStopped == true)
    }
}
