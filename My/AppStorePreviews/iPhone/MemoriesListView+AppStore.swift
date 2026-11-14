#if DEBUG
import SwiftUI

extension AppStorePreviewHost {
    @MainActor
    static var memories: some View {
        return NavigationStack {
            MemoriesListView()
        }
        .environment(AppStorePreviewHost.makePersonaRepo())
        .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
        .environment(Palette())
        .preferredColorScheme(.dark)
    }
}

#Preview("AppStore – Memories") {
    AppStorePreviewHost.memories
}
#endif
