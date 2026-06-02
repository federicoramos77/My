import SwiftUI

struct ChatHeaderView: View {
    let persona: Persona?
    let onTapInfo: () -> Void

    private var isAppStoreShot: Bool {
        #if DEBUG
        return DebugFlags.appStoreShot != nil
        #else
        return false
        #endif
    }

    var body: some View {
        Button(action: onTapInfo) {
            HStack(spacing: 10) {
                PersonaImage(
                    kind: .headshot,
                    displayName: persona?.displayName ?? "?",
                    size: Theme.Header.personaImageSize
                )
                Text(persona?.displayName ?? "Loading…")
                    .font(Theme.Typography.serifItalic(size: 18))
                    .foregroundStyle(Theme.Ink.textPrimary)
                // Marketing screenshots render the principal toolbar item at its
                // compact ideal size, so the greedy spacer is dropped in shot mode
                // to keep the persona name centered like the rest of the set.
                if !isAppStoreShot {
                    Spacer(minLength: 8)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Ink.textTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(persona?.displayName ?? "Loading")
        .accessibilityHint("Open settings")
        .accessibilityAddTraits(.isButton)
    }
}

#if DEBUG
#Preview("Loaded") {
    ChatHeaderView(persona: .preview, onTapInfo: {})
        .padding()
        .background(Theme.Ink.surface)
        .environment(PreviewSupport.personaRepo())
        .environment(Palette())
        .preferredColorScheme(.dark)
}

#Preview("Loading (no persona)") {
    ChatHeaderView(persona: nil, onTapInfo: {})
        .padding()
        .background(Theme.Ink.surface)
        .environment(PreviewSupport.personaRepo(persona: nil))
        .environment(Palette())
        .preferredColorScheme(.dark)
}

#Preview("Long name") {
    var p = Persona.preview
    p.displayName = "Alessandra Esperanza"
    return ChatHeaderView(persona: p, onTapInfo: {})
        .padding()
        .background(Theme.Ink.surface)
        .environment(PreviewSupport.personaRepo(persona: p))
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
