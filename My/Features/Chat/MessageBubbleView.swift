import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessage
    /// Kept for API stability — no tail in Dark/Ink palette.
    let isLastInRun: Bool

    @Environment(Palette.self) private var palette

    private var isOutgoing: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isOutgoing { Spacer(minLength: 60) }
            VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 2) {
                bubble
                if message.status == .failed {
                    Text("Not delivered")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 4)
                }
            }
            if !isOutgoing { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        let prefix = isOutgoing ? "You said" : "They said"
        let suffix = message.status == .failed ? ", not delivered" : ""
        return "\(prefix): \(message.text)\(suffix)"
    }

    private var bubble: some View {
        Text(message.text)
            .font(.system(size: 16))
            .foregroundStyle(isOutgoing ? palette.onAccent : Theme.Ink.textPrimary)
            .padding(.vertical, Theme.Bubble.verticalPadding)
            .padding(.horizontal, Theme.Bubble.horizontalPadding)
            .background(
                RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                    .fill(isOutgoing ? palette.accent : Theme.Ink.card)
            )
            .opacity(message.status == .sending ? 0.85 : 1.0)
            .frame(maxWidth: Theme.Bubble.maxWidth, alignment: isOutgoing ? .trailing : .leading)
            .textSelection(.enabled)
    }
}

#if DEBUG
#Preview("Conversation") {
    VStack(spacing: 6) {
        MessageBubbleView(message: .previewIncoming, isLastInRun: true)
        MessageBubbleView(message: .previewOutgoing, isLastInRun: true)
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
