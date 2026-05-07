import SwiftUI

struct PersonaNameView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @FocusState private var focused: Bool
    let onNext: () -> Void

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.name.progressIndex,
            title: "What's their name?",
            subtitle: "It's how their texts will appear. You can change it later."
        ) {
            VStack(alignment: .leading, spacing: 20) {
                TextField("", text: $input.displayName, prompt: Text("Name").foregroundColor(Theme.Ink.placeholder))
                    .focused($focused)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.next)
                    .font(Theme.Typography.serif(size: 32, weight: .medium))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .padding(.vertical, 14)
                    .padding(.horizontal, 18)
                    .background(Theme.Ink.card)
                    .clipShape(.rect(cornerRadius: 16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(Theme.Ink.separator, lineWidth: 0.6)
                    )
                    .onSubmit {
                        if canProceed { onNext() }
                    }
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                            focused = true
                        }
                    }

                Stepper(value: $input.age, in: 18...120) {
                    HStack {
                        Text("Age")
                            .font(.system(size: 17))
                            .foregroundStyle(Theme.Ink.textPrimary)
                        Spacer()
                        Text("\(input.age)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.Ink.textSecondary)
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 16)
                .background(Theme.Ink.card)
                .clipShape(.rect(cornerRadius: 14))
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Theme.Ink.separator, lineWidth: 0.6)
                )

                HStack(spacing: 8) {
                    ForEach(Gender.allCases) { g in
                        GenderChip(
                            gender: g,
                            isSelected: vm.input.gender == g
                        ) {
                            HapticFeedback.tap()
                            vm.input.gender = g
                        }
                    }
                }
            }
        } footer: {
            PrimaryButton(title: "Continue", isEnabled: canProceed, action: onNext)
        }
    }

    private var canProceed: Bool {
        !vm.input.trimmedDisplayName.isEmpty && vm.input.age >= 18
    }
}

private struct GenderChip: View {
    let gender: Gender
    let isSelected: Bool
    let action: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        Button(action: action) {
            Text(gender.label)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isSelected ? palette.onAccent : Theme.Ink.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(isSelected ? palette.accent : Theme.Ink.card)
                .clipShape(.rect(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(isSelected ? palette.accent : Theme.Ink.separator,
                                lineWidth: isSelected ? 1.5 : 0.6)
                )
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.15), value: isSelected)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaNameView(onNext: {})
            .environment(OnboardingViewModel(personaService: PersonaService(backend: MockPersonaBackend())))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
