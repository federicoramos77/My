import Foundation
import OSLog

/// Runs each user message's own moderation check and writes the verdict as
/// delivery state. One task per message, so a later send never cancels an
/// earlier bubble's check.
@MainActor
final class ChatModerationRunner {
    var onQueued: () -> Void = {}
    var onFlagged: (ModerationAlert) -> Void = { _ in }

    private let chat: ChatRepository
    private let moderation: ModerationChecking
    private let retryDelays: [Double]
    private var tasks: [String: Task<Void, Never>] = [:]

    init(chat: ChatRepository, moderation: ModerationChecking, retryDelays: [Double]) {
        self.chat = chat
        self.moderation = moderation
        self.retryDelays = retryDelays
    }

    func moderate(_ id: String) {
        guard tasks[id] == nil else { return }
        tasks[id] = Task { [weak self] in
            await self?.run(id)
            guard !Task.isCancelled else { return }
            self?.tasks[id] = nil
        }
    }

    func awaitAll() async {
        for task in tasks.values {
            await task.value
        }
    }

    func cancelAll() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
    }

    private func run(_ id: String) async {
        guard let text = chat.messages.first(where: { $0.id == id && $0.status == .checking })?.text else { return }
        var delays = retryDelays[...]
        while true {
            do {
                try await moderation.check(text)
                guard isStillChecking(id) else { return }
                chat.setDelivery(ids: [id], status: .queued)
                onQueued()
                return
            } catch let ModerationError.flagged(categories) {
                guard isStillChecking(id) else { return }
                chat.setDelivery(ids: [id], status: .failed, failure: ChatMessage.Failure(.flagged))
                HapticFeedback.error()
                Log.chat.notice("Moderation flagged message=\(id, privacy: .public): \(categories.joined(separator: ","), privacy: .public)")
                onFlagged(ModerationAlert(messageId: id, originalText: text, categories: categories))
                return
            } catch is AIConsentError {
                guard isStillChecking(id) else { return }
                chat.setDelivery(ids: [id], status: .failed, failure: ChatMessage.Failure(.handoff, code: "consent"))
                return
            } catch {
                guard isStillChecking(id) else { return }
                guard let delay = delays.popFirst() else {
                    chat.setDelivery(ids: [id], status: .failed, failure: ChatMessage.Failure(.moderationUnavailable))
                    Log.chat.notice("Moderation unavailable message=\(id, privacy: .public)")
                    return
                }
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
            }
        }
    }

    private func isStillChecking(_ id: String) -> Bool {
        !Task.isCancelled && chat.messages.contains { $0.id == id && $0.status == .checking }
    }
}
