import Foundation

nonisolated struct ChatTurn: Equatable, Sendable {
    let id: String
    let messageIds: [String]

    static func pending(in messages: [ChatMessage]) -> ChatTurn? {
        let queued = messages
            .filter { $0.role == .user && $0.status == .queued }
            .sorted { $0.createdAt < $1.createdAt }
        guard let last = queued.last else { return nil }
        return ChatTurn(id: last.id, messageIds: queued.map(\.id))
    }

    static func history(for turn: ChatTurn, in messages: [ChatMessage]) -> [ChatMessage] {
        let turnIds = Set(turn.messageIds)
        let ordered = messages
            .filter { isSettled($0) || turnIds.contains($0.id) }
            .sorted { $0.createdAt < $1.createdAt }
        guard let end = ordered.lastIndex(where: { $0.id == turn.id }) else {
            return Array(ordered.suffix(ChatHistoryWindow.maxTurns))
        }
        return Array(ordered[...end].suffix(ChatHistoryWindow.maxTurns))
    }

    static func lastReplyISO(before turn: ChatTurn, in messages: [ChatMessage]) -> String? {
        let turnIds = Set(turn.messageIds)
        guard let turnStart = messages.filter({ turnIds.contains($0.id) }).map(\.createdAt).min() else {
            return nil
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return messages
            .filter { $0.role == .assistant && $0.createdAt < turnStart }
            .map(\.createdAt)
            .max()
            .map { formatter.string(from: $0) }
    }

    static func settledHistory(_ messages: [ChatMessage]) -> [ChatMessage] {
        messages.filter(isSettled)
    }

    static func revivable(in messages: [ChatMessage]) -> [ChatMessage] {
        let lastAssistant = messages.filter { $0.role == .assistant }.map(\.createdAt).max()
        return messages
            .filter { message in
                guard message.role == .user,
                      message.status == .failed,
                      message.failure?.category != .flagged
                else { return false }
                guard let lastAssistant else { return true }
                return message.createdAt > lastAssistant
            }
            .sorted { $0.createdAt < $1.createdAt }
    }

    static func isInUnansweredTail(_ id: String, in messages: [ChatMessage]) -> Bool {
        guard let message = messages.first(where: { $0.id == id }), message.role == .user else {
            return false
        }
        guard let lastAssistant = messages.filter({ $0.role == .assistant }).map(\.createdAt).max() else {
            return true
        }
        return message.createdAt > lastAssistant
    }

    private static func isSettled(_ message: ChatMessage) -> Bool {
        message.role == .assistant || message.status == .sent || message.status == .submitted
    }
}
