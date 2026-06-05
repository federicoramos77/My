import Foundation

/// The stepped "here's what's happening" copy shown beneath the halo on
/// `GeneratingView` while the persona is generated server-side. The lines
/// advance on a fixed cadence and hold on the final, reassuring line until
/// generation completes (and the view navigates away). The motion itself is
/// what signals "this isn't frozen" — so there's no static reassurance copy.
enum GeneratingCopy {
    /// Ordered progress lines. They loosely narrate the server pipeline —
    /// personality, backstory and relationships, then the look, then the
    /// portrait — without promising exact timing. `GeneratingView` cross-fades
    /// them one at a time and holds on the last line.
    static let steps: [String] = [
        "Lighting the spark…",
        "Shaping a personality…",
        "Dreaming up a past…",
        "Gathering the people they love…",
        "Settling on a look…",
        "Picking out an outfit…",
        "Bringing their face into focus…",
        "Almost ready to say hi…",
    ]

    /// How long each line shows before advancing to the next.
    static let stepInterval: TimeInterval = 10
}
