import SwiftUI

struct PersonaStyleView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    let onNext: () -> Void

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.style.progressIndex,
            title: "How \(input.gender.questionAuxiliary) \(input.gender.subjectPronoun) text?",
            subtitle: "\(input.gender.possessivePronoun.capitalized) voice, and how often \(input.gender.subjectPronoun) \(input.gender.verb("reach", singular: "reaches")) out."
        ) {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("VOICE")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Ink.textTertiary)
                        .tracking(0.8)
                    StyleSegmented(selection: $input.textingStyle)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("HOW OFTEN \(input.gender.subjectPronoun.uppercased()) \(input.gender.verb("text", singular: "texts").uppercased()) FIRST")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.Ink.textTertiary)
                        .tracking(0.8)
                    VStack(spacing: 8) {
                        ForEach(TextingFrequency.allCases) { freq in
                            FrequencyRow(
                                frequency: freq,
                                isSelected: input.textingFrequency == freq
                            ) {
                                HapticFeedback.tap()
                                input.textingFrequency = freq
                            }
                        }
                    }
                }
            }
        } footer: {
            PrimaryButton(title: "Continue", action: onNext)
        }
    }
}

private struct StyleSegmented: View {
    @Binding var selection: TextingStyle

    @Environment(Palette.self) private var palette

    var body: some View {
        HStack(spacing: 6) {
            ForEach(TextingStyle.allCases) { style in
                let isSelected = selection == style
                Button {
                    HapticFeedback.tap()
                    selection = style
                } label: {
                    Text(style.label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isSelected ? palette.onAccent : Theme.Ink.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(isSelected ? palette.accent : Color.clear)
                        .clipShape(.capsule)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Theme.Ink.card)
        .clipShape(.capsule)
        .overlay(
            Capsule().stroke(Theme.Ink.separator, lineWidth: 0.6)
        )
        .animation(.smooth(duration: 0.15), value: selection)
    }
}

private struct FrequencyRow: View {
    let frequency: TextingFrequency
    let isSelected: Bool
    let action: () -> Void

    @Environment(Palette.self) private var palette

    var body: some View {
        Button(action: action) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(frequency.label)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(frequency.hint)
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? palette.accent : Theme.Ink.dim)
            }
            .padding(14)
            .background(Theme.Ink.card)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? palette.accent : Theme.Ink.separator, lineWidth: isSelected ? 1.5 : 0.6)
            )
            .clipShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.12), value: isSelected)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaStyleView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
