import SwiftUI

struct PersonaImage: View {
    let url: URL?
    let displayName: String
    let size: CGFloat

    init(url: URL?, displayName: String, size: CGFloat = 40) {
        self.url = url
        self.displayName = displayName
        self.size = size
    }

    var body: some View {
        Group {
            if let url, isHTTPURL(url) {
                AsyncImage(url: url, transaction: .init(animation: .smooth)) { phase in
                    switch phase {
                    case .empty:
                        PersonaMark(size: size)
                    case .success(let image):
                        image.resizable().scaledToFill()
                    case .failure:
                        PersonaMark(size: size)
                    @unknown default:
                        PersonaMark(size: size)
                    }
                }
            } else {
                PersonaMark(size: size)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }

    private func isHTTPURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

#if DEBUG
#Preview {
    HStack(spacing: 16) {
        PersonaImage(url: nil, displayName: "Mira", size: 64)
        PersonaImage(url: nil, displayName: "Alex", size: 64)
        PersonaImage(url: nil, displayName: "Sam", size: 64)
    }
    .padding(40)
    .background(Theme.Ink.surface)
    .environment(Palette())
}
#endif
