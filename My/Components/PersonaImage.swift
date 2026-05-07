import SwiftUI

struct PersonaImage: View {
    let url: URL?
    let storagePath: String?
    let displayName: String
    let size: CGFloat
    let aspectRatio: CGFloat       // height / width — 1.0 for circle/square
    let cornerRadius: CGFloat?     // nil → circle clip

    init(
        url: URL?,
        storagePath: String? = nil,
        displayName: String,
        size: CGFloat = 40,
        aspectRatio: CGFloat = 1.0,
        cornerRadius: CGFloat? = nil
    ) {
        self.url = url
        self.storagePath = storagePath
        self.displayName = displayName
        self.size = size
        self.aspectRatio = aspectRatio
        self.cornerRadius = cornerRadius
    }

    private var width: CGFloat { size }
    private var height: CGFloat { size * aspectRatio }
    private var fallbackMarkSize: CGFloat { min(width, height) }

    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url, transaction: .init(animation: .smooth)) { phase in
                    switch phase {
                    case .empty:
                        PersonaMark(size: fallbackMarkSize)
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        PersonaMark(size: fallbackMarkSize)
                    @unknown default:
                        PersonaMark(size: fallbackMarkSize)
                    }
                }
            } else {
                PersonaMark(size: fallbackMarkSize)
            }
        }
        .frame(width: width, height: height)
        .clipShape(clipShape)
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
    HStack(spacing: 16) {
        PersonaImage(url: nil, displayName: "Mira", size: 80)
        PersonaImage(
            url: nil,
            displayName: "Mira",
            size: 110,
            aspectRatio: 1.5,
            cornerRadius: 22
        )
    }
    .padding(40)
    .background(Theme.Ink.surface)
    .environment(Palette())
}
#endif
