import SwiftUI

struct PersonaRelationshipView: View {
    @Environment(OnboardingViewModel.self) private var vm
    let onNext: () -> Void
    
    var body: some View {
        @Bindable var vm = vm
        OnboardingScreen(
            step: OnboardingStep.relationship.progressIndex,
            title: "Who \(vm.input.gender.questionWithBe) to you?",
            subtitle: "This shapes how \(vm.input.gender.subjectPronoun) \(vm.input.gender.verb("talk", singular: "talks")) to you."
        ) {
            VStack(spacing: 12) {
                ForEach(Relationship.allCases) { rel in
                    RelationshipCard(
                        relationship: rel,
                        gender: vm.input.gender,
                        isSelected: vm.input.relationship == rel
                    ) {
                        HapticFeedback.tap()
                        vm.input.relationship = rel
                    }
                }
            }
        } footer: {
            PrimaryButton(title: "Continue", action: onNext)
        }
    }
}

private struct RelationshipCard: View {
    let relationship: Relationship
    let gender: Gender
    let isSelected: Bool
    let action: () -> Void
    
    @Environment(Palette.self) private var palette
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(isSelected ? palette.onAccent : palette.accent)
                    .frame(width: 48, height: 48)
                    .background(isSelected ? palette.accent : palette.accentSoft)
                    .clipShape(.rect(cornerRadius: 12))
                
                VStack(alignment: .leading, spacing: 2) {
                    Text(relationship.label)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(blurb)
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer()
            }
            .padding(16)
            .background(Theme.Ink.card)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(isSelected ? palette.accent : Theme.Ink.separator, lineWidth: isSelected ? 1.5 : 0.6)
            )
            .clipShape(.rect(cornerRadius: 14))
            .overlay(alignment: .trailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(palette.accent)
                        .padding(.trailing)
                }
            }
        }
        .buttonStyle(.plain)
        .animation(.smooth(duration: 0.15), value: isSelected)
    }
    
    private var icon: String {
        switch relationship {
            case .friend: "person.2.fill"
            case .partner: "heart.fill"
            case .mentor: "graduationcap.fill"
            case .sibling: "person.crop.circle.fill"
        }
    }
    
    private var blurb: String {
        switch relationship {
            case .friend: "Casual, supportive, easy to talk to."
            case .partner: "Warmer, more personal, knows you well."
            case .mentor: "Asks better questions than \(gender.subjectPronoun) \(gender.verb("answer", singular: "answers"))."
            case .sibling: "Honest, teasing, in your corner."
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaRelationshipView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
