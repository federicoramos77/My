import SwiftUI

struct AgeGateView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    @State private var underageTapped = false
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: OnboardingStep.ageGate.progressIndex,
            title: "What is your age group?"
        ) {
            VStack(spacing: 12) {
                
                ForEach(AgeGroup.allCases) { group in
                    ageButton(for: group)
                }
                
                Spacer()
                
                if underageTapped {
                    Text("This app is allowed for users aged 18 and above.")
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        } footer: {
            PrimaryButton(
                title: "Continue",
                isEnabled: vm.input.ageGroup?.isAdult == true,
                action: onNext
            )
        }
    }

    private func ageButton(for group: AgeGroup) -> some View {
        let isSelected = vm.input.ageGroup == group
            || (group == .under18 && underageTapped)
        return Button {
            select(group)
        } label: {
            Text(group.label)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.Ink.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(Theme.Ink.card)
                .clipShape(.capsule)
                .overlay(
                    Capsule()
                        .stroke(
                            isSelected ? palette.accent : Theme.Ink.separator,
                            lineWidth: isSelected ? 2 : 0.6
                        )
                )
        }
        .buttonStyle(.plain)
    }

    private func select(_ group: AgeGroup) {
        HapticFeedback.tap()
        if group.isAdult {
            underageTapped = false
            vm.input.ageGroup = group
            if let age = group.representativeAge {
                vm.input.age = age
            }
        } else {
            underageTapped = true
            vm.input.ageGroup = nil
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AgeGateView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
