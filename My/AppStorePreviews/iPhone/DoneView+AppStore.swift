#if DEBUG
import SwiftUI

extension AppStorePreviewHost {
    @MainActor
    static var personaReady: some View {
        let repo = AppStorePreviewHost.makePersonaRepo()
        let vm = OnboardingViewModel.preview()
        vm.input.displayName = Persona.preview.displayName
        vm.generatedPersona = .preview
        return NavigationStack {
            DoneView(onSayHi: {})
                .environment(vm)
                .environment(AuthService.preview())
                .environment(repo)
                .environment(Palette())
        }
        .preferredColorScheme(.dark)
    }
}

#Preview("AppStore – Persona ready") {
    AppStorePreviewHost.personaReady
}
#endif
