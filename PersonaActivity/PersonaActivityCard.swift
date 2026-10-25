import ActivityKit
import SwiftUI
import WidgetKit

struct PersonaActivityCard: View {
    let attributes: PersonaCreationAttributes
    let state: PersonaCreationAttributes.ContentState
    var isStale = false

    private var appearance: PersonaActivityAppearance { .init(hue: attributes.hue) }

    var body: some View {
        HStack(spacing: 16) {
            PersonaActivityPortrait(state: state, appearance: appearance, size: 64, isStale: isStale)
            VStack(alignment: .leading, spacing: 6) {
                Text(state.phase == .ready ? "Meet \(attributes.personaName)" : attributes.personaName)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .lineLimit(1)
                Text(isStale ? "Taking longer than usual. Tap to check." : subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if state.phase == .ready {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(appearance.accent)
                    .accessibilityHidden(true)
            }
        }
        .padding(18)
        .background {
            LinearGradient(colors: [appearance.accent.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                .background(Theme.Ink.surface)
        }
    }

    private var subtitle: String {
        switch state.phase {
        case .generating: "Shaping their personality and appearance…"
        case .portraits: "A few finishing touches on their photos…"
        case .ready: "Your persona is ready. Tap to say hi."
        case .failed: "Open My to try again or choose a persona."
        case .cancelled: "You can choose a ready-made persona in My."
        }
    }
}
