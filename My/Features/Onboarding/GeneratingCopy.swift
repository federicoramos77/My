import Foundation

/// The stepped "here's what's happening" copy shown beneath the halo on
/// `GeneratingView` while the persona is generated server-side. The lines
/// advance on a fixed cadence and hold on the final, reassuring line until
/// generation completes (and the view navigates away). The motion itself is
/// what signals "this isn't frozen" — so there's no static reassurance copy.
enum GeneratingCopy {
    /// Ordered progress lines. They loosely narrate the server pipeline —
    /// personality + backstory + wardrobe, then the reference sheet, then the
    /// derived portrait — without promising exact timing.
    static let steps: [String] = [
        "Lighting the spark…",
        "Shaping a personality…",
        "Dreaming up a past…",
        "Gathering the people they love…",
        "Settling on a look…",
        "Picking out an outfit…",
        "Bringing their face into focus…",
        "Adding the final touches…",
    ]

    /// How long each line shows before advancing to the next.
    static let stepInterval: TimeInterval = 10

    /// Which line is visible after `elapsed` seconds. Clamps into range and
    /// holds on the last line, so the sequence never loops or runs off the end.
    static func stepIndex(
        forElapsed elapsed: TimeInterval,
        interval: TimeInterval = stepInterval
    ) -> Int {
        guard interval > 0 else { return 0 }
        let raw = Int(elapsed / interval)
        return min(max(raw, 0), steps.count - 1)
    }
}
