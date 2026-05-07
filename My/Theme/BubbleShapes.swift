import SwiftUI

/// Uniformly-rounded bubble. The Dark/Ink palette uses no tails, so this
/// reduces to a `RoundedRectangle` — Side and tail flags are kept for API
/// stability with existing call sites.
struct BubbleShape: Shape {
    enum Side { case leading, trailing }

    let side: Side
    let hasTail: Bool
    var cornerRadius: CGFloat = Theme.Bubble.cornerRadius

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
    }
}
