#if DEBUG
import SwiftUI

extension AppStorePreviewHost {
    @MainActor
    static var memories: some View {
        NavigationStack {
            MemoriesListView()
        }
        .environment(AppStorePreviewHost.makePersonaRepo())
        .environment(PreviewSupport.memoryRepo(seed: AppStoreMemoryFixture.memories))
        .environment(Palette())
        .preferredColorScheme(.dark)
    }
}

@MainActor
private enum AppStoreMemoryFixture {
    static let memories: [Memory] = [
        item("home", "Lives in Lisbon with a dog named Maple", importance: 1, source: .user),
        item("coffee", "Takes their coffee black", importance: 0.9),
        item("writing", "Writes best on quiet Sunday mornings", importance: 0.85),
        item("sister", "Calls their sister every Thursday", importance: 0.8),
        item("film", "Learning to shoot on 35mm film", importance: 0.75),
        item("bakeries", "Saves good bakeries for weekend walks", importance: 0.7),
        item("race", "Signed up for their first 10K", importance: 0.65),
        item("birthday", "Prefers a low-key birthday dinner", importance: 0.6, source: .user)
    ]

    private static func item(
        _ id: String,
        _ text: String,
        importance: Double,
        source: MemorySource = .auto
    ) -> Memory {
        Memory(
            id: id,
            text: text,
            importance: importance,
            createdAt: Date(timeIntervalSince1970: 1_783_512_000),
            updatedAt: Date(timeIntervalSince1970: 1_783_512_000),
            source: source,
            personaId: Persona.defaultId,
            isEnabled: true
        )
    }
}

#Preview("AppStore – Memories") {
    AppStorePreviewHost.memories
}
#endif
