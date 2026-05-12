#if DEBUG
import SwiftUI

#Preview("AppStore – Interests") {
    let vm = OnboardingViewModel.preview()
    vm.input.displayName = "Mira"
    vm.input.interests = Set(PersonaCatalog.interests.shuffled().prefix(5))
    return NavigationStack {
        PersonaInterestsView(onNext: {})
            .environment(vm)
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
