import Foundation

/// Assembles a `ProactiveContextBundle` for the `proactiveMessage` callable.
///
/// Pure value transform: takes already-loaded persona / message / memory
/// state and packages them into the wire shape. Lives as its own type so
/// the assembly can be unit-tested without booting the orchestrator.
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
                    text: msg.text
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
