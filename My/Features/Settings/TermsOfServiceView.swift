import SwiftUI

struct TermsOfServiceView: View {
    @Environment(Palette.self) private var palette

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            LegalDocumentWebView(
                resourceName: "terms-of-service",
                accentHex: palette.accent.legalDocumentHex
            )
        }
        .navigationTitle("Terms of Service")
        .navigationBarTitleDisplayMode(.inline)
        .appNavigationBarBackground()
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        TermsOfServiceView()
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
