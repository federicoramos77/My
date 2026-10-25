#if DEBUG
import ActivityKit
import SwiftUI

/// Local-only runtime verification. Launch with -PersonaActivityDemo.
struct PersonaActivityDemoView: View {
    @State private var activity: Activity<PersonaCreationAttributes>?
    @State private var message = "No server calls or image generation."

    var body: some View {
        VStack(spacing: 24) {
            Text("Persona Live Activity").font(.title2)
            Text(message).font(.footnote).multilineTextAlignment(.center)
            Button("Start demo") { Task { await start() } }
            Button("Finishing photos") { Task { await update(.portraits) } }
            Button("Ready with headshot") { Task { await update(.ready) } }
            Button("Failed") { Task { await update(.failed) } }
            Button("Cancel and dismiss") { Task { await update(.cancelled) } }
        }
        .buttonStyle(.borderedProminent)
        .padding(24)
        .preferredColorScheme(.dark)
    }

    private func start() async {
        if let activity { await activity.end(nil, dismissalPolicy: .immediate) }
        do {
            activity = try Activity.request(
                attributes: PersonaCreationAttributes(requestID: "demo-\(UUID())", personaName: "Mira", startedAt: .now, hue: Palette.savedHue),
                content: ActivityContent(state: .init(phase: .generating), staleDate: .now.addingTimeInterval(660)),
                pushType: nil
            )
            message = "Demo started. Check the Dynamic Island or Lock Screen."
        } catch { message = error.localizedDescription }
    }

    private func update(_ phase: PersonaCreationAttributes.Phase) async {
        guard let activity else { return }
        let headshot = phase == .ready ? UIImage(named: "example-1-headshot").flatMap(PersonaCreationActivity.thumbnail) : nil
        let content = ActivityContent(state: PersonaCreationAttributes.ContentState(phase: phase, headshotBase64: headshot), staleDate: nil)
        if phase.isTerminal {
            await activity.end(content, dismissalPolicy: phase == .cancelled ? .immediate : .after(.now.addingTimeInterval(900)))
        } else {
            await activity.update(content)
        }
        message = phase.label
    }
}
#endif
