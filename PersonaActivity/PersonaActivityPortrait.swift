import SwiftUI
import UIKit

struct PersonaActivityPortrait: View {
    let state: PersonaCreationAttributes.ContentState
    let appearance: PersonaActivityAppearance
    let size: CGFloat
    var isStale = false

    var body: some View {
        Group {
            if state.phase == .ready,
               let encoded = state.headshotBase64,
               let bytes = Data(base64Encoded: encoded),
               let image = UIImage(data: bytes) {
                Image(uiImage: image)
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFill()
            } else {
                Image(appearance.iconName(for: size))
                    .resizable()
                    .renderingMode(.original)
                    .scaledToFill()
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: size * 0.23))
        .overlay(alignment: .bottomTrailing) {
            if state.phase != .generating || isStale {
                Image(systemName: isStale ? "clock" : state.phase.symbol)
                    .font(.system(size: size * 0.19, weight: .bold))
                    .foregroundStyle(Theme.Ink.surface)
                    .frame(width: size * 0.38, height: size * 0.38)
                    .background(appearance.accent, in: .circle)
                    .overlay(Circle().strokeBorder(Theme.Ink.surface, lineWidth: size * 0.035))
                    .offset(x: size * 0.04, y: size * 0.04)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isStale ? "Taking longer than usual" : state.phase.label)
    }
}
