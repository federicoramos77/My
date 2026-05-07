import SwiftUI

struct PersonaAppearanceView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @FocusState private var focused: Bool
    let onNext: () -> Void

    private let maxLength = 280

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.appearance.progressIndex,
            title: "What do they look like?",
            subtitle: "Describe them. We'll generate their portrait."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $input.appearancePrompt)
                    .focused($focused)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 160)
                    .background(Theme.Ink.card)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Theme.Ink.separator, lineWidth: 0.6)
                    )
                    .overlay(alignment: .topLeading) {
                        if input.appearancePrompt.isEmpty {
                            Text("Brown hair, soft smile, warm lighting…")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.Ink.placeholder)
                                .padding(.top, 20)
                                .padding(.leading, 16)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: input.appearancePrompt) { _, new in
                        if new.count > maxLength {
                            input.appearancePrompt = String(new.prefix(maxLength))
                        }
                    }

                HStack {
                    Label("Don't describe real people or minors.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.Ink.textSecondary)
                    Spacer()
                    Text("\(input.appearancePrompt.count)/\(maxLength)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Ink.textTertiary)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    focused = true
                }
            }
        } footer: {
            PrimaryButton(title: "Continue", isEnabled: canProceed, action: onNext)
        }
    }

    private var canProceed: Bool {
        vm.input.trimmedAppearance.count >= 12
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaAppearanceView(onNext: {})
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
