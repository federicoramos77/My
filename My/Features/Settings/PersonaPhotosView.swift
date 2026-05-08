import SwiftUI

struct PersonaPhotosView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette

    @State private var zoomedKind: PersonaImageKind?

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 24) {
                    photoCard(kind: .headshot, aspect: 1.0, cornerRadius: 24)
                    photoCard(kind: .fullbody, aspect: 1.5, cornerRadius: 24)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .navigationTitle(personaRepo.persona?.displayName ?? "Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .fullScreenCover(item: $zoomedKind) { kind in
            ZoomedPhotoView(kind: kind, displayName: personaRepo.persona?.displayName ?? "")
        }
    }

    @ViewBuilder
    private func photoCard(kind: PersonaImageKind, aspect: CGFloat, cornerRadius: CGFloat) -> some View {
        let displayName = personaRepo.persona?.displayName ?? ""
        Button {
            HapticFeedback.tap()
            zoomedKind = kind
        } label: {
            GeometryReader { proxy in
                let width = proxy.size.width
                PersonaImage(
                    kind: kind,
                    displayName: displayName,
                    size: width,
                    aspectRatio: aspect,
                    cornerRadius: cornerRadius
                )
            }
            .aspectRatio(1 / aspect, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Theme.Ink.separator, lineWidth: 0.6)
            )
            .shadow(color: palette.accentDeep.opacity(0.18), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(.plain)
    }
}

extension PersonaImageKind: Identifiable {
    public var id: String { rawValue }
}

private struct ZoomedPhotoView: View {
    let kind: PersonaImageKind
    let displayName: String

    var body: some View {
        ZoomablePhotoContainer {
            GeometryReader { proxy in
                let size = min(proxy.size.width, proxy.size.height / aspectRatio)
                PersonaImage(
                    kind: kind,
                    displayName: displayName,
                    size: size,
                    aspectRatio: aspectRatio,
                    cornerRadius: 0
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var aspectRatio: CGFloat {
        switch kind {
        case .headshot: 1.0
        case .fullbody: 1.5
        }
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    return NavigationStack {
        PersonaPhotosView()
            .environment(repo)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
