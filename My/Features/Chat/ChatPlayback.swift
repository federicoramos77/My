import Foundation

/// Client-side pacing for the persona's reply. Debounce and retry timing
/// lives in `ChatTurnTiming`.
enum ChatPlayback {
    static let typingBaseSeconds: Double = 1.2
    static let typingPerCharacterSeconds: Double = 0.10
    static let typingJitterRange: ClosedRange<Double> = 0.9...1.25
    static let typingMinSeconds: Double = 1.6
    static let typingMaxSeconds: Double = 8.0

    /// Lets the "sending photo" indicator register even when the image
    /// returns instantly from cache.
    static let photoSettleSeconds: Double = 0.6
}
