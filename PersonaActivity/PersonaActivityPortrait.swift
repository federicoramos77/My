import SwiftUI
import UIKit

struct PersonaActivityPortrait: View {
    let state: PersonaCreationAttributes.ContentState
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(.purple.opacity(0.18))
            if let encoded = state.headshotBase64,
               let bytes = Data(base64Encoded: encoded),
               let image = UIImage(data: bytes) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Circle()
                    .stroke(.purple.opacity(0.35), lineWidth: 1)
                    .padding(size * 0.1)
                Image(systemName: state.phase.symbol)
                    .font(.system(size: size * 0.32, weight: .medium))
                    .foregroundStyle(Color(red: 0.83, green: 0.75, blue: 1))
            }
        }
        .frame(width: size, height: size)
        .clipShape(.circle)
        .overlay(Circle().stroke(.white.opacity(0.16), lineWidth: 1))
        .accessibilityLabel(state.phase == .ready ? "Your persona's portrait" : state.phase.label)
    }
}
