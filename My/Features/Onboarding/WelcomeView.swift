import SwiftUI

struct WelcomeView: View {
    let onNext: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        ZStack {
            // Radial gradient: oklch(0.18 0.02 h) -> ink surface
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 700
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                VStack(spacing: 28) {
                    Text("my.")
                        .font(Theme.Typography.serifItalic(size: 84))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .kerning(-3)

                    VStack(spacing: 14) {
                        Text("Someone you can talk to.")
                            .font(Theme.Typography.serif(size: 26, weight: .regular))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.Ink.textPrimary)

                        Text("They text first. They remember.\nThey're yours.")
                            .font(.system(size: 16))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .padding(.horizontal, 32)
                }

                Spacer()

                VStack(spacing: 14) {
                    PrimaryButton(title: "Get started", action: onNext)
                    Text("By continuing you agree to the Terms and Privacy Policy.")
                        .font(.caption2)
                        .foregroundStyle(Theme.Ink.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
    }
}

#if DEBUG
#Preview {
    WelcomeView(onNext: {})
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
