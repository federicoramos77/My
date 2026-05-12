import SwiftUI
import SwiftData

struct PersonaPhotosView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette

    @State private var tab: Tab = .persona
    @State private var zoomedKind: PersonaImageKind?
    @State private var zoomedChatPhoto: ChatPhotoItem?

    @Query(
        filter: #Predicate<ChatMessageEntity> { $0.imageMimeType != nil },
        sort: \ChatMessageEntity.createdAt,
        order: .reverse
    ) private var chatPhotoEntities: [ChatMessageEntity]

    private enum Tab: String, CaseIterable, Identifiable {
        case persona = "Persona"
        case chats = "Chats"
        var id: String { rawValue }
    }

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            VStack(spacing: 0) {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 12)

                switch tab {
                case .persona: personaTab
                case .chats: chatsTab
                }
            }
        }
        .navigationTitle(personaRepo.persona?.displayName ?? "Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .fullScreenCover(item: $zoomedKind) { kind in
            ZoomedPhotoView(kind: kind, displayName: personaRepo.persona?.displayName ?? "")
        }
        .fullScreenCover(item: $zoomedChatPhoto) { item in
            ZoomablePhotoContainer {
                if let image = UIImage(data: item.data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            }
        }
    }

    private var personaTab: some View {
        ScrollView {
            VStack(spacing: 24) {
                photoCard(kind: .headshot, aspect: 1.0, cornerRadius: 24)
                photoCard(kind: .fullbody, aspect: 1.5, cornerRadius: 24)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
    }

    @ViewBuilder
    private var chatsTab: some View {
        if chatPhotoEntities.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(Theme.Ink.textTertiary)
                Text("No chat photos yet")
                    .font(.subheadline)
                    .foregroundStyle(Theme.Ink.textSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4),
                    spacing: 2
                ) {
                    ForEach(chatPhotoEntities, id: \.id) { entity in
                        ChatPhotoGridCell(entity: entity) { data in
                            zoomedChatPhoto = ChatPhotoItem(id: entity.id, data: data)
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 32)
            }
        }
    }

    @ViewBuilder
    private func photoCard(kind: PersonaImageKind, aspect: CGFloat, cornerRadius: CGFloat) -> some View {
        let displayName = personaRepo.persona?.displayName ?? ""
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Button {
            HapticFeedback.tap()
            zoomedKind = kind
        } label: {
            Color.clear
                .aspectRatio(1 / aspect, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    PersonaImage(
                        kind: kind,
                        displayName: displayName,
                        size: nil,
                        aspectRatio: aspect,
                        cornerRadius: cornerRadius
                    )
                }
                .clipShape(shape)
                .overlay(shape.stroke(Theme.Ink.separator, lineWidth: 0.6))
                .shadow(color: palette.accentDeep.opacity(0.18), radius: 14, x: 0, y: 6)
        }
        .buttonStyle(.plain)
    }
}

private struct ChatPhotoItem: Identifiable {
    let id: String
    let data: Data
}

private struct ChatPhotoGridCell: View {
    let entity: ChatMessageEntity
    let onTap: (Data) -> Void

    @State private var image: UIImage?
    @State private var data: Data?

    var body: some View {
        Button {
            guard let data else { return }
            HapticFeedback.tap()
            onTap(data)
        } label: {
            Color.black
                .frame(height: 100)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                    }
                }
                .clipped()
        }
        .buttonStyle(.plain)
        .task(id: entity.id) {
            let bytes = entity.imageData
            data = bytes
            image = bytes.flatMap(UIImage.init(data:))
        }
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
            PersonaImage(
                kind: kind,
                displayName: displayName,
                size: nil,
                aspectRatio: aspectRatio,
                cornerRadius: 0
            )
            .aspectRatio(1 / aspectRatio, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
#Preview("Chats tab, populated") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)

    let context = container.mainContext
    let selfies = [
        "01-chad-selfie", "02-chad-selfie",
        "03-sol-selfie", "04-sol-selfie",
        "05-alex-selfie", "06-alex-selfie",
        "07-billie-selfie", "08-billie-selfie",
        "09-robert-selfie", "10-eli-selfie",
    ]
    let povs = (1...10).map { String(format: "%02d-persona-pov", $0) }
    let samples: [(name: String, framing: String)] =
        selfies.map { ($0, "selfie") } + povs.map { ($0, "pov") }
    for (idx, sample) in samples.enumerated() {
        guard let image = UIImage(named: sample.name),
              let data = image.jpegData(compressionQuality: 0.85) else { continue }
        context.insert(ChatMessageEntity(
            id: "preview-photo-\(idx)",
            roleRaw: "assistant",
            text: "",
            createdAt: Date().addingTimeInterval(TimeInterval(-idx * 600)),
            clientCreatedAt: Date().addingTimeInterval(TimeInterval(-idx * 600)),
            statusRaw: "delivered",
            imageData: data,
            imageMimeType: "image/jpeg",
            imageScene: "sample scene",
            imageFramingRaw: sample.framing
        ))
    }

    return NavigationStack {
        PersonaPhotosView()
            .environment(repo)
            .environment(Palette())
    }
    .modelContainer(container)
    .preferredColorScheme(.dark)
}

#Preview("Chats tab, empty") {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    return NavigationStack {
        PersonaPhotosView()
            .environment(repo)
            .environment(Palette())
    }
    .modelContainer(container)
    .preferredColorScheme(.dark)
}

#endif
