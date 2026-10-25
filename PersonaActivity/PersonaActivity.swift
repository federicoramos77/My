import ActivityKit
import SwiftUI
import WidgetKit

struct PersonaActivity: Widget {
    /// Lets the canvas render expiration without waiting for a running activity.
    var isStalePreview = false

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PersonaCreationAttributes.self) { context in
            PersonaActivityCard(attributes: context.attributes, state: context.state, isStale: context.isStale || isStalePreview)
                .widgetURL(context.state.phase == .ready ? PersonaActivityLink.readyURL(requestID: context.attributes.requestID) : nil)
                .activityBackgroundTint(Theme.Ink.surface)
                .activitySystemActionForegroundColor(PersonaActivityAppearance(hue: context.attributes.hue).accent)
        } dynamicIsland: { context in
            let appearance = PersonaActivityAppearance(hue: context.attributes.hue)
            let isStale = context.isStale || isStalePreview
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PersonaActivityPortrait(state: context.state, appearance: appearance, size: 48, isStale: isStale)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(context.attributes.personaName)
                            .font(.headline)
                        Text(isStale ? "Open My to check progress" : context.state.phase.label)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.bottom, 6)
                }
            } compactLeading: {
                PersonaActivityPortrait(state: context.state, appearance: appearance, size: 24, isStale: isStale)
            } compactTrailing: {
                Image(systemName: isStale ? "clock" : context.state.phase.isTerminal ? context.state.phase.symbol : "ellipsis")
                    .foregroundStyle(appearance.accent)
                    .accessibilityLabel(context.state.phase.label)
            } minimal: {
                PersonaActivityPortrait(state: context.state, appearance: appearance, size: 24, isStale: isStale)
            }
            .widgetURL(context.state.phase == .ready ? PersonaActivityLink.readyURL(requestID: context.attributes.requestID) : nil)
            .keylineTint(appearance.accent)
        }
    }
}
