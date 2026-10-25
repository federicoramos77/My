import ActivityKit
import SwiftUI
import WidgetKit

struct PersonaActivityCard: View {
    let attributes: PersonaCreationAttributes
    let state: PersonaCreationAttributes.ContentState
    var isStale = false
    private let lilac = Color(red: 0.78, green: 0.69, blue: 1)

    var body: some View {
        HStack(spacing: 16) {
            PersonaActivityPortrait(state: state, size: 64)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("MY · YOUR PERSONA")
                        .font(.caption2.weight(.semibold))
                        .tracking(1.4)
                        .foregroundStyle(lilac)
                    Spacer(minLength: 4)
                    if !state.phase.isTerminal, !isStale {
                        Text(attributes.startedAt, style: .timer)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.white.opacity(0.55))
                            .frame(maxWidth: 60, alignment: .trailing)
                    }
                }
                Text(state.phase == .ready ? "Meet \(attributes.personaName)" : attributes.personaName)
                    .font(.system(.title3, design: .serif, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text(isStale ? "Taking longer than usual. Tap to check." : subtitle)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.68))
                    .lineLimit(2)
            }
            if state.phase == .ready {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(lilac)
                    .accessibilityHidden(true)
            }
        }
        .padding(18)
        .background {
            LinearGradient(colors: [lilac.opacity(0.14), .clear], startPoint: .topLeading, endPoint: .bottomTrailing)
                .background(Color(red: 0.065, green: 0.055, blue: 0.09))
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
