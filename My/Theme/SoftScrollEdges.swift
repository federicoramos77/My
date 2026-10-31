import SwiftUI

extension View {
    /// Use the same edge treatment on every scrolling surface, preserving iOS 18 support.
    @ViewBuilder
    func softScrollEdges() -> some View {
        if #available(iOS 26, *) {
            scrollEdgeEffectStyle(.soft, for: .all)
        } else {
            self
        }
    }

    /// Let modern navigation bars use the scroll edge effect instead of an opaque fill.
    @ViewBuilder
    func appNavigationBarBackground() -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            toolbarBackground(Theme.Ink.surface, for: .navigationBar)
                .toolbarBackground(.visible, for: .navigationBar)
        }
    }
}
