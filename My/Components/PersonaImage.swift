import SwiftUI

/// Local-first persona image. Reads decoded bytes from `PersonaRepository`,
/// which is itself backed by SwiftData. Falls back to `PersonaMark` until
/// hydration completes — never fetches over the network at render time.
struct PersonaImage: View {
    @Environment(PersonaRepository.self) private var repo

    let kind: PersonaImageKind
    let displayName: String
    /// When nil, the view fills its parent; the parent is responsible for
    /// supplying the aspect ratio (e.g. via `.aspectRatio(_:contentMode:)`).
    let size: CGFloat?
    let aspectRatio: CGFloat       // height / width — 1.0 for circle/square
    let cornerRadius: CGFloat?     // nil → circle clip

    init(
        kind: PersonaImageKind,
        displayName: String,
        size: CGFloat? = 40,
        aspectRatio: CGFloat = 1.0,
        cornerRadius: CGFloat? = nil
    ) {
        self.kind = kind
        self.displayName = displayName
        self.size = size
        self.aspectRatio = aspectRatio
        self.cornerRadius = cornerRadius
    }

    var body: some View {
        let image = repo.image(kind: kind)
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else {
                PersonaMark(size: size.map { min($0, $0 * aspectRatio) } ?? 80)
            }
        }
        .modifier(SizingModifier(size: size, aspectRatio: aspectRatio))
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

private struct SizingModifier: ViewModifier {
    let size: CGFloat?
    let aspectRatio: CGFloat

    func body(content: Content) -> some View {
        if let size {
            content.frame(width: size, height: size * aspectRatio)
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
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
