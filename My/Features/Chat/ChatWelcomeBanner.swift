import SwiftUI

struct ChatWelcomeBanner: View {
    let personaName: String
    @Environment(Palette.self) private var palette

    var body: some View {
        VStack(spacing: 8) {
            Label("Say hi to \(personaName)", systemImage: "hand.wave")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(palette.accent)
            Text("A simple hello is a lovely place to start. Share a little about your day, or ask a question.")
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textSecondary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(palette.accentSoft, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}
