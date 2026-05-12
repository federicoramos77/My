#if DEBUG
import SwiftUI

#Preview("AppStore – Persona ready") {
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
#endif
