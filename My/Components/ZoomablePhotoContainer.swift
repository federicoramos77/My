import SwiftUI

/// Fullscreen black backdrop with pinch-to-zoom (1×–4×), pan when zoomed,
/// double-tap toggle (1× ↔ 2×), and a top-right xmark dismiss button.
/// Reused by Settings → Persona Photos and chat-time persona photos so the
/// gesture model is consistent and there's only one place to evolve it.
struct ZoomablePhotoContainer<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: () -> Content

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            content()
                .scaleEffect(scale)
                .offset(offset)
                .gesture(
                    MagnifyGesture()
                        .onChanged { value in
                            scale = max(1, min(lastScale * value.magnification, 4))
                        }
                        .onEnded { _ in
                            lastScale = scale
                            if scale <= 1 { resetTransform() }
                        }
                        .simultaneously(with:
                            DragGesture()
                                .onChanged { value in
                                    guard scale > 1 else { return }
                                    offset = CGSize(
                                        width: lastOffset.width + value.translation.width,
                                        height: lastOffset.height + value.translation.height
                                    )
                                }
                                .onEnded { _ in
                                    lastOffset = offset
                                }
                        )
                )
                .onTapGesture(count: 2) {
                    withAnimation(.smooth) {
                        if scale > 1 {
                            resetTransform()
                        } else {
                            scale = 2
                            lastScale = 2
                        }
                    }
                }

            VStack {
                HStack {
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(.black.opacity(0.5), in: Circle())
                    }
                    .padding(.trailing, 18)
                    .padding(.top, 12)
                }
                Spacer()
            }
        }
        .statusBar(hidden: true)
    }

    private func resetTransform() {
        withAnimation(.smooth) {
            scale = 1
            lastScale = 1
            offset = .zero
            lastOffset = .zero
        }
    }
}
