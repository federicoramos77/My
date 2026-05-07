import SwiftUI

struct PrimaryButton: View {
    let title: String
    var isEnabled: Bool = true
    var isLoading: Bool = false
    let action: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        Button(action: action) {
            ZStack {
                Text(title)
                    .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView().tint(palette.onAccent)
                }
            }
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isEnabled ? palette.onAccent : Theme.Ink.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(isEnabled ? palette.accent : Theme.Ink.card)
            .clipShape(.rect(cornerRadius: 18))
        }
        .disabled(!isEnabled || isLoading)
        .animation(.smooth(duration: 0.15), value: isEnabled)
        .animation(.smooth(duration: 0.15), value: isLoading)
    }
}

struct SecondaryButton: View {
    let title: String
    var isEnabled: Bool = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(isEnabled ? Theme.Ink.textPrimary : Theme.Ink.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Theme.Ink.card)
                .clipShape(.rect(cornerRadius: 18))
        }
        .disabled(!isEnabled)
    }
}

#if DEBUG
#Preview {
    VStack(spacing: 16) {
        PrimaryButton(title: "Continue", isEnabled: true) {}
        PrimaryButton(title: "Continue", isEnabled: false) {}
        PrimaryButton(title: "Continue", isEnabled: true, isLoading: true) {}
        SecondaryButton(title: "Skip") {}
    }
    .padding()
    .background(Theme.Ink.surface)
    .environment(Palette())
}
#endif
