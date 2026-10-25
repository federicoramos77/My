import ActivityKit
import SwiftUI
import WidgetKit

struct PersonaActivity: Widget {
    /// Lets the canvas render expiration without waiting for a running activity.
    var isStalePreview = false

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PersonaCreationAttributes.self) { context in
            PersonaActivityCard(attributes: context.attributes, state: context.state, isStale: context.isStale || isStalePreview)
                .activityBackgroundTint(Color(red: 0.065, green: 0.055, blue: 0.09))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PersonaActivityPortrait(state: context.state, size: 48)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if !context.state.phase.isTerminal, !context.isStale, !isStalePreview {
                        Text(context.attributes.startedAt, style: .timer)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 64)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.attributes.personaName)
                            .font(.headline)
                        Text(context.isStale || isStalePreview ? "Open My to check progress" : context.state.phase.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 6)
                }
            } compactLeading: {
                PersonaActivityPortrait(state: context.state, size: 24)
            } compactTrailing: {
                Image(systemName: context.state.phase.isTerminal ? context.state.phase.symbol : "ellipsis")
                    .foregroundStyle(.purple.opacity(0.85))
                    .accessibilityLabel(context.state.phase.label)
            } minimal: {
                PersonaActivityPortrait(state: context.state, size: 24)
            }
            .keylineTint(.purple)
        }
    }
}
