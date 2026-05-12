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
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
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
