#if DEBUG
import SwiftUI

#Preview("AppStore – Memories") {
    NavigationStack {
        MemoriesListView()
    }
    .environment(AppStorePreviewHost.makePersonaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
