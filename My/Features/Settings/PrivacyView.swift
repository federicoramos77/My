import SwiftUI

struct PrivacyView: View {
    @Environment(Palette.self) private var palette

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            LegalDocumentWebView(
                resourceName: "privacy-policy",
                accentHex: palette.accent.legalDocumentHex
            )
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .appNavigationBarBackground()
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PrivacyView()
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
