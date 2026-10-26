import SwiftUI

struct PersonaReviewView: View {
    @Environment(OnboardingViewModel.self) private var vm
    let onConfirm: () -> Void

    var body: some View {
        OnboardingScreen(
            step: OnboardingStep.review.progressIndex,
            title: "Sound right?",
            subtitle: "We'll bring \(displayName) to life next."
        ) {
            VStack(alignment: .leading, spacing: 16) {
                summaryRow(label: "Name", value: displayName)
                summaryRow(label: "Age", value: "\(vm.input.age)")
                summaryRow(label: "Gender", value: vm.input.gender.label)
                summaryRow(label: "Relationship", value: vm.input.relationship.label)
                summaryRow(
                    label: "Personality",
                    value: vm.input.personalityTraits.sorted().map(\.capitalized).joined(separator: ", ")
                )
                summaryRow(
                    label: "Interests",
                    value: vm.input.interests.sorted().map(\.capitalized).joined(separator: ", ")
                )
                summaryRow(label: "Voice", value: vm.input.textingStyle.label)
                summaryRow(label: "Texts you", value: vm.input.textingFrequency.label.lowercased())
                summaryRow(label: "Looks like", value: vm.input.trimmedAppearance, multiline: true)
                if !vm.input.trimmedNotes.isEmpty {
                    summaryRow(label: "Notes", value: vm.input.trimmedNotes, multiline: true)
                }
            }
            .padding(18)
            .background(Theme.Ink.card)
            .clipShape(.rect(cornerRadius: 16))
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Theme.Ink.separator, lineWidth: 0.6)
            )
        } footer: {
            Text("Your first custom persona is free. Premium lets you create more. Creation usually takes about 2 minutes; you can cancel while it runs.")
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textSecondary)
                .multilineTextAlignment(.center)
            PrimaryButton(title: "Bring \(displayName) to life", isEnabled: vm.input.isValid, action: onConfirm)
        }
    }

    private var displayName: String {
        let trimmed = vm.input.trimmedDisplayName
        return trimmed.isEmpty ? vm.input.gender.objectPronoun : trimmed
    }

    @ViewBuilder
    private func summaryRow(label: String, value: String, multiline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.Ink.textTertiary)
                .tracking(0.6)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 15))
                .foregroundStyle(Theme.Ink.textPrimary)
                .lineLimit(multiline ? nil : 2)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#if DEBUG
#Preview {
    let vm = OnboardingViewModel.preview()
    vm.input.ageGroup = .range30to44
    vm.input.displayName = "Mira"
    vm.input.personalityTraits = ["warm", "playful", "curious"]
    vm.input.interests = ["coffee", "indie music"]
    vm.input.appearancePrompt = "warm smile, soft lighting"
    return NavigationStack {
        PersonaReviewView(onConfirm: {})
            .environment(vm)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
