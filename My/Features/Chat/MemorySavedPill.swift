import SwiftUI

struct MemorySavedPill: View {
    let text: String
    let onManageMemories: () -> Void

    @State private var isExpanded = false
    @Environment(Palette.self) private var palette

    var body: some View {
        VStack(spacing: 6) {
            Button(action: toggleDetails) {
                HStack(spacing: 6) {
                    Label("Memory saved", systemImage: "sparkle")
                        .labelStyle(.titleAndIcon)
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .accessibilityHidden(true)
                }
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Theme.Ink.card.opacity(0.5), in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Memory saved")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hide saved memory details" : "Show saved memory details")

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text)
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Manage memories", action: onManageMemories)
                        .font(.footnote)
                        .foregroundStyle(palette.accent)
                        .frame(minHeight: 44)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Ink.card.opacity(0.5), in: .rect(cornerRadius: 12))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }

    private func toggleDetails() {
        HapticFeedback.tap()
        isExpanded.toggle()
    }
}

#if DEBUG
#Preview("Memory saved") {
    MemorySavedPill(text: "Prefers taking a walk after lunch.", onManageMemories: {})
        .environment(Palette())
        .padding(.vertical)
        .background(Theme.Ink.surface)
        .preferredColorScheme(.dark)
}
#endif
