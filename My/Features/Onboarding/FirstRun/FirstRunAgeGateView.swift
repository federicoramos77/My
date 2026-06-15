import SwiftUI

struct FirstRunAgeGateView: View {
    @Environment(FirstRunViewModel.self) private var vm
    @Environment(Palette.self) private var palette
    @State private var underageTapped = false
    let onNext: () -> Void

    var body: some View {
        OnboardingScreen(
            step: 1,
            totalSteps: FirstRunStep.totalProgressSteps,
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
                isEnabled: vm.ageGroup?.isAdult == true,
                action: onNext
            )
        }
    }

    private func ageButton(for group: AgeGroup) -> some View {
        let isSelected = vm.ageGroup == group || (group == .under18 && underageTapped)
        return Button {
            HapticFeedback.tap()
            if group.isAdult {
                underageTapped = false
                vm.ageGroup = group
            } else {
                underageTapped = true
                vm.ageGroup = nil
            }
        } label: {
            Text(group.label)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Theme.Ink.textPrimary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22)
                .background(Theme.Ink.card)
                .clipShape(.capsule)
                .overlay(
                    Capsule().stroke(
                        isSelected ? palette.accent : Theme.Ink.separator,
                        lineWidth: isSelected ? 2 : 0.6
                    )
                )
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        FirstRunAgeGateView(onNext: {})
            .environment(FirstRunViewModel(
                personaService: PersonaService(backend: MockPersonaBackend()),
                personaRepository: {
                    let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
                    return PersonaRepository(store: store)
                }()
            ))
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
