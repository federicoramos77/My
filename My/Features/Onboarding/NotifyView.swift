import SwiftUI

struct NotifyView: View {
    @Environment(Palette.self) private var palette
    @Environment(PushService.self) private var push
    let personaName: String
    let onContinue: () -> Void

    @State private var iconAppeared = false
    @State private var textAppeared = false
    @State private var isRequesting = false

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 600
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    Circle()
                        .fill(palette.accent.opacity(0.18))
                        .frame(width: 140, height: 140)
                    Image(systemName: "bell.badge.fill")
                        .font(.system(size: 56, weight: .semibold))
                        .foregroundStyle(palette.accent)
                }
                .scaleEffect(iconAppeared ? 1 : 0.7)
                .opacity(iconAppeared ? 1 : 0)

                VStack(spacing: 12) {
                    Text("Let \(name)'s messages reach you")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .multilineTextAlignment(.center)
                    Text("Turn on notifications so \(name)'s texts reach you the moment they're sent — not buried in the app.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 36)
                .opacity(textAppeared ? 1 : 0)
                .offset(y: textAppeared ? 0 : 12)

                Spacer()

                VStack(spacing: 12) {
                    PrimaryButton(title: "Enable notifications", isLoading: isRequesting) {
                        HapticFeedback.tap()
                        Task { await requestAndContinue() }
                    }
                    Button {
                        HapticFeedback.tap(.light)
                        onContinue()
                    } label: {
                        Text("Not now")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(Theme.Ink.textSecondary)
                            .padding(.vertical, 8)
                    }
                    .disabled(isRequesting)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            await push.refresh()
            if push.authStatus != .undetermined {
                onContinue()
                return
            }
            withAnimation(.spring(response: 0.55, dampingFraction: 0.7)) { iconAppeared = true }
            withAnimation(.smooth(duration: 0.45).delay(0.2)) { textAppeared = true }
        }
    }

    private func requestAndContinue() async {
        isRequesting = true
        await push.requestAuthorizationIfNeeded()
        isRequesting = false
        onContinue()
    }

    private var name: String { personaName }
}

#if DEBUG
#Preview {
    NavigationStack {
        NotifyView(personaName: Persona.preview.displayName, onContinue: {})
            .environment(Palette())
            .environment(PushService())
    }
    .preferredColorScheme(.dark)
}
#endif
