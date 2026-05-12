#if DEBUG
import SwiftUI

#Preview("AppStore – Personality") {
    let vm = OnboardingViewModel.preview()
    vm.input.displayName = "Mira"
    vm.input.personalityTraits = Set(PersonaCatalog.personalityTraits.shuffled().prefix(4))
    return NavigationStack {
        PersonaPersonalityView(onNext: {})
            .environment(vm)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
