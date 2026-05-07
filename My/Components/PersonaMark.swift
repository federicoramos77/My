import SwiftUI

/// Concentric "rings" mark used as the persona's visual identity / fallback.
/// Faithful Swift port of the design's `<AvatarMark variant="rings">` SVG:
/// two thin tinted rings around a solid filled disc, all hue-driven.
struct PersonaMark: View {
    let size: CGFloat

    @Environment(Palette.self) private var palette

    var body: some View {
        let hue = palette.hue
        // Proportions match the 100×100 viewBox of the design.
        // Outer ring: r=46, stroke 1, opacity 0.5
        // Middle ring: r=34, stroke 1.2, opacity 0.7
        // Inner disc:  r=20, filled
        let outerDiameter  = size * 0.92
        let middleDiameter = size * 0.68
        let innerDiameter  = size * 0.40
        let outerStroke    = max(0.5, size * 0.01)
        let middleStroke   = max(0.6, size * 0.012)

        ZStack {
            Circle()
                .stroke(
                    Color(oklchL: 0.75, c: 0.08, h: hue).opacity(0.5),
                    lineWidth: outerStroke
                )
                .frame(width: outerDiameter, height: outerDiameter)

            Circle()
                .stroke(
                    Color(oklchL: 0.65, c: 0.12, h: hue).opacity(0.7),
                    lineWidth: middleStroke
                )
                .frame(width: middleDiameter, height: middleDiameter)

            Circle()
                .fill(Color(oklchL: 0.62, c: 0.14, h: hue))
                .frame(width: innerDiameter, height: innerDiameter)
        }
        .frame(width: size, height: size)
    }
}

#if DEBUG
#Preview {
    HStack(spacing: 24) {
        PersonaMark(size: 36)
        PersonaMark(size: 64)
        PersonaMark(size: 96)
        PersonaMark(size: 140)
    }
    .padding(40)
    .background(Theme.Ink.surface)
    .environment(Palette())
}
#endif
