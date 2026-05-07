import Foundation
import OSLog

/// Buffers incoming character deltas and flushes them to a SwiftUI-observable
/// `displayText` at a humanized rate. Punctuation slightly slows output.
@Observable
final class StreamingTextRenderer {
    private(set) var displayText: String = ""
    private(set) var isFlushing: Bool = false

    private var pending: String = ""
    private var task: Task<Void, Never>?

    private let baseCharsPerSecond: Double

    init(baseCharsPerSecond: Double = 38) {
        self.baseCharsPerSecond = baseCharsPerSecond
    }

    func reset() {
        task?.cancel()
        task = nil
        displayText = ""
        pending = ""
        isFlushing = false
    }

    func enqueue(_ text: String) {
        pending.append(text)
        startIfNeeded()
    }

    func finalize(_ fullText: String) {
        task?.cancel()
        task = nil
        displayText = fullText
        pending = ""
        isFlushing = false
    }

    private func startIfNeeded() {
        guard task == nil else { return }
        isFlushing = true
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled, !self.pending.isEmpty {
                let next = self.pending.removeFirst()
                self.displayText.append(next)
                let baseDelay = 1.0 / max(self.baseCharsPerSecond, 1)
                let jitter = Double.random(in: 0.65...1.45)
                let punctBoost: Double = {
                    if ".!?".contains(next) { return 7.5 }
                    if ",;:".contains(next) { return 3.0 }
                    if next == " " { return 1.4 }
                    return 1.0
                }()
                let delay = baseDelay * jitter * punctBoost
                try? await Task.sleep(for: .seconds(delay))
            }
            self.isFlushing = false
            self.task = nil
        }
    }
}
