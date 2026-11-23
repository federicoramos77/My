#if DEBUG
import SwiftUI

extension AppStorePreviewHost {
    @MainActor
    static var interests: some View {
        let vm = OnboardingViewModel.preview()
        vm.input.displayName = "Mira"
        vm.input.gender = .woman
        vm.input.interests = ["photography", "reading", "hiking", "cooking", "sports"]
        return NavigationStack {
            PersonaInterestsView(onNext: {})
                .environment(vm)
                .environment(Palette())
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("AppStore – Interests") {
    AppStorePreviewHost.interests
}
#endif
