import SwiftUI

struct DoneView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    let onSayHi: () -> Void

    @State private var appeared = false

    var body: some View {
        ZStack {
            RadialGradient(
                colors: [palette.welcomeBackgroundCenter, Theme.Ink.surface],
                center: .center,
                startRadius: 0,
                endRadius: 700
            )
            .ignoresSafeArea()

            VStack(spacing: 28) {
                Spacer()
                VStack(spacing: 24) {
                    PersonaImage(
                        url: vm.generatedPersona?.referenceURL,
                        displayName: vm.input.trimmedDisplayName,
                        size: 168
                    )
                    .shadow(color: palette.accentDeep.opacity(0.35), radius: 24, x: 0, y: 12)
                    .scaleEffect(appeared ? 1 : 0.7)
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 6) {
                        Text(name)
                            .font(Theme.Typography.serif(size: 34, weight: .medium))
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 10)
                }
                Spacer()
                PrimaryButton(title: "Say hi to \(name)") {
                    HapticFeedback.success()
                    onSayHi()
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 32)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            withAnimation(.smooth(duration: 0.6)) {
                appeared = true
            }
        }
    }

    private var name: String {
        vm.generatedPersona?.displayName ?? vm.input.trimmedDisplayName
    }

    private var subtitle: String {
        guard let p = vm.generatedPersona else { return "Ready when you are." }
        return "\(p.relationship.label) · \(p.textingStyle.label)"
    }
}

#if DEBUG
#Preview {
    let vm = OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend()))
    vm.generatedPersona = .preview
    vm.input.displayName = Persona.preview.displayName
    return NavigationStack {
        DoneView(onSayHi: {})
            .environment(vm)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
