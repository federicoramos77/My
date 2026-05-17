import Foundation

/// Builds the `ProactiveContextBundle` for `setProactiveContext`, snapped
/// on app background so the cron has fresh context when it next fires.
///
/// ### Why a 40-message tail
/// Same cap as the chat callable (`MAX_HISTORY = 40`). Going wider buys
/// little signal — the persona's recent conversational thread is what
/// matters for follow-ups. Older context is captured by long-term memory.
nonisolated struct ProactiveContextBundler: Sendable {
    static let maxHistory = 40

    private static let isoFormatter: ISO8601DateFormatter = {
        let fmt = ISO8601DateFormatter()
        fmt.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fmt
    }()

    func buildBundle(
        persona: Persona,
        history: [ChatMessage],
        memoryTexts: [String],
        personaSelfFactTexts: [String],
        now: Date = .init(),
        timeZone: TimeZone = .current
    ) -> ProactiveContextBundle {
        let trimmed = history
            .suffix(Self.maxHistory)
            .map { msg in
                ProactiveContextBundle.ChatHistoryItem(
                    role: msg.role.rawValue,
                    text: msg.historyText
                )
            }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let hour = calendar.component(.hour, from: now)

        return ProactiveContextBundle(
            history: trimmed,
            memories: memoryTexts,
            personaSelfFacts: personaSelfFactTexts,
            persona: PersonaContextDTO(persona),
            localNow: .init(iso: Self.isoFormatter.string(from: now), hour: hour)
        )
    }
}
