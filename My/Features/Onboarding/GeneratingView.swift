import SwiftUI

struct GeneratingView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    let onComplete: () -> Void
    let onRetry: () -> Void

    @State private var pulseScale: CGFloat = 0.9
    @State private var ringRotation: Double = 0

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 600
            )
            .ignoresSafeArea()

            VStack(spacing: 32) {
                Spacer()
                ZStack {
                    Circle()
                        .stroke(palette.accent.opacity(0.18), lineWidth: 3)
                        .frame(width: 180, height: 180)
                    Circle()
                        .trim(from: 0, to: 0.3)
                        .stroke(palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .frame(width: 180, height: 180)
                        .rotationEffect(.degrees(ringRotation))
                    PersonaImage(
                        kind: .headshot,
                        displayName: vm.input.trimmedDisplayName,
                        size: 130
                    )
                    .scaleEffect(pulseScale)
                }
                .onAppear {
                    withAnimation(.linear(duration: 1.6).repeatForever(autoreverses: false)) {
                        ringRotation = 360
                    }
                    withAnimation(.smooth(duration: 1.4).repeatForever(autoreverses: true)) {
                        pulseScale = 1.05
                    }
                }

                VStack(spacing: 10) {
                    Text(headline)
                        .font(Theme.Typography.serif(size: 22, weight: .medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(subhead)
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .padding(.horizontal, 24)

                Spacer()

                if case .failed(let message) = vm.generationPhase {
                    VStack(spacing: 12) {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)
                        PrimaryButton(title: "Try again") {
                            Task { await vm.retry(uid: auth.currentUid ?? "anonymous") }
                        }
                        .padding(.horizontal, 24)
                    }
                    .padding(.bottom, 32)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .task {
            if vm.generationPhase == .idle {
                await vm.generate(uid: auth.currentUid ?? "anonymous")
            }
        }
        .onChange(of: vm.generationPhase) { _, new in
            if new == .complete {
                onComplete()
            }
        }
    }

    private var headline: String {
        switch vm.generationPhase {
        case .idle, .generating: return "Bringing \(name) to life…"
        case .complete: return "Ready."
        case .failed: return "Something went wrong."
        }
    }

    private var subhead: String {
        switch vm.generationPhase {
        case .idle, .generating: return "Painting their portrait — this takes a moment."
        case .complete: return ""
        case .failed: return ""
        }
    }

    private var name: String {
        let trimmed = vm.input.trimmedDisplayName
        return trimmed.isEmpty ? "them" : trimmed
    }
}

#if DEBUG
#Preview {
    let container = ChatStore.makeInMemoryContainer()
    let store = PersonaStore(container: container)
    let repo = PersonaRepository(store: store)
    repo.setForPreview(.preview)
    let vm = OnboardingViewModel(
        personaService: PersonaService(backend: MockPersonaBackend()),
        personaRepository: repo
    )
    vm.input.displayName = "Mira"
    return NavigationStack {
        GeneratingView(onComplete: {}, onRetry: {})
            .environment(vm)
            .environment(AuthService.preview())
            .environment(repo)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
