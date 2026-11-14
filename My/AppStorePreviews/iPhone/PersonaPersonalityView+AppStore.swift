#if DEBUG
import SwiftUI

extension AppStorePreviewHost {
    @MainActor
    static var personality: some View {
        let vm = OnboardingViewModel.preview()
        vm.input.displayName = "Mira"
        vm.input.gender = .woman
        vm.input.personalityTraits = ["ambitious", "sarcastic", "supportive", "mysterious"]
        return NavigationStack {
            PersonaPersonalityView(onNext: {})
                .environment(vm)
                .environment(Palette())
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("AppStore – Personality") {
    AppStorePreviewHost.personality
}
#endif
