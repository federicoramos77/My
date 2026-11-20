import SwiftUI

struct MemorySavedPill: View {
    let text: String
    let onManageMemories: () -> Void

    @State private var isExpanded = false
    @Environment(Palette.self) private var palette

    var body: some View {
        VStack(spacing: 6) {
            Button(action: toggleDetails) {
                HStack(spacing: 4) {
                    Label("Memory saved", systemImage: "sparkle")
                        .labelStyle(.titleAndIcon)
                    Image(systemName: "chevron.down")
                        .imageScale(.small)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .font(.caption)
                .foregroundStyle(Theme.Ink.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Theme.Ink.card.opacity(0.5), in: Capsule())
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Memory saved")
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityHint(isExpanded ? "Hide saved memory details" : "Show saved memory details")

            if isExpanded {
                VStack(alignment: .leading, spacing: 4) {
                    Text(text)
                        .font(.caption)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button("Manage memories", action: onManageMemories)
                        .font(.caption)
                        .foregroundStyle(palette.accent)
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.Ink.card.opacity(0.5), in: .rect(cornerRadius: 12))
                .transition(.opacity.combined(with: .scale(scale: 0.95, anchor: .top)))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 24)
    }

    private func toggleDetails() {
        HapticFeedback.tap()
        withAnimation(.snappy) {
            isExpanded.toggle()
        }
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
