import Foundation

/// Every wait and retry bound `ChatTurnCoordinator` uses. Seconds throughout.
nonisolated struct ChatTurnTiming: Sendable {
    /// A follow-up send restarts this pause, so the user can chain messages
    /// without the persona jumping in mid-thought.
    var preReplyDelay: ClosedRange<Double>
    /// After the pause, the turn waits until the composer has been empty
    /// *and* untouched for `composerQuietPeriod` — that catches "send, then
    /// pick the keyboard straight back up". A forgotten draft releases the
    /// turn after `maxComposerWait`; an open camera never does.
    var composerPoll: Double
    var composerQuietPeriod: Double
    var maxComposerWait: Double
    var moderationRetryDelays: [Double]
    var kickoffRetryDelays: [Double]
    var listenerRetryDelays: [Double]
    /// Function `timeoutSeconds: 600` plus margin; matches the server's
    /// `CLAIM_STALE_MS`, after which it re-claims the doc.
    var stallTimeout: Double

    static let live = ChatTurnTiming(
        preReplyDelay: 3.5...5.0,
        composerPoll: 0.4,
        composerQuietPeriod: 2.5,
        maxComposerWait: 30,
        moderationRetryDelays: [1, 3],
        kickoffRetryDelays: [2, 6],
        listenerRetryDelays: [1, 3, 9],
        stallTimeout: 660
    )

    #if DEBUG
    static let immediate = ChatTurnTiming(
        preReplyDelay: 0...0,
        composerPoll: 0.01,
        composerQuietPeriod: 0,
        maxComposerWait: 30,
        moderationRetryDelays: [0, 0],
        kickoffRetryDelays: [0, 0],
        listenerRetryDelays: [0, 0, 0],
        stallTimeout: 660
    )
    #endif
}
