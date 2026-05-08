import SwiftUI

/// Local-first persona image. Reads decoded bytes from `PersonaRepository`,
/// which is itself backed by SwiftData. Falls back to `PersonaMark` until
/// hydration completes — never fetches over the network at render time.
struct PersonaImage: View {
    @Environment(PersonaRepository.self) private var repo

    let kind: PersonaImageKind
    let displayName: String
    let size: CGFloat
    let aspectRatio: CGFloat       // height / width — 1.0 for circle/square
    let cornerRadius: CGFloat?     // nil → circle clip

    init(
        kind: PersonaImageKind,
        displayName: String,
        size: CGFloat = 40,
        aspectRatio: CGFloat = 1.0,
        cornerRadius: CGFloat? = nil
    ) {
        self.kind = kind
        self.displayName = displayName
        self.size = size
        self.aspectRatio = aspectRatio
        self.cornerRadius = cornerRadius
    }

    private var width: CGFloat { size }
    private var height: CGFloat { size * aspectRatio }
    private var fallbackMarkSize: CGFloat { min(width, height) }

    var body: some View {
        let image = repo.image(kind: kind)
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                PersonaMark(size: fallbackMarkSize)
            }
        }
        .frame(width: width, height: height)
        .clipShape(clipShape)
        .animation(.smooth, value: image == nil)
    }

    private var clipShape: AnyShape {
        if let cornerRadius {
            AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            AnyShape(Circle())
        }
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    return HStack(spacing: 16) {
        PersonaImage(kind: .headshot, displayName: "Mira", size: 80)
        PersonaImage(
            kind: .fullbody,
            displayName: "Mira",
            size: 110,
            aspectRatio: 1.5,
            cornerRadius: 22
        )
    }
    .padding(40)
    .background(Theme.Ink.surface)
    .environment(repo)
    .environment(Palette())
}
#endif
