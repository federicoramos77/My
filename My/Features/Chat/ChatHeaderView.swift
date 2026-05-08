import SwiftUI

struct ChatHeaderView: View {
    let persona: Persona?
    let onTapInfo: () -> Void

    var body: some View {
        Button(action: onTapInfo) {
            HStack(spacing: 10) {
                PersonaImage(
                    kind: .headshot,
                    displayName: persona?.displayName ?? "?",
                    size: Theme.Header.personaImageSize
                )
                VStack(alignment: .leading, spacing: 0) {
                    Text(persona?.displayName ?? "Loading…")
                        .font(Theme.Typography.serifItalic(size: 18))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    if let p = persona {
                        Text(p.relationship.label.lowercased())
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Theme.Ink.textTertiary)
                    }
                }
                Spacer(minLength: 8)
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
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    return ChatHeaderView(persona: .preview, onTapInfo: {})
        .padding()
        .background(Theme.Ink.surface)
        .environment(repo)
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
