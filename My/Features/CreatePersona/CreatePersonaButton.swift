import SwiftUI

/// Shared entry point so onboarding and Settings use the same lifetime gate.
struct CreatePersonaButton: View {
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @AppStorage(PersonaCreationLedger.didConsumeFreeCreateKey) private var usedCreation = false
    @State private var isChecking = false
    @State private var showAccessMessage = false
    @State private var accessMessage = ""
    let onCreate: () -> Void

    var body: some View {
        Button {
            Task { await checkAccess() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.plus")
                    .foregroundStyle(palette.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(usedCreation ? "Custom persona already created" : "Create your own")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(usedCreation ? "Your one-time creation has been used." : "Optional · One custom persona, free · About 2 minutes to generate")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if isChecking {
                    ProgressView().accessibilityLabel("Checking availability")
                }
            }
            .padding(.vertical, 8)
        }
        .disabled(isChecking || usedCreation)
        .alert("Custom persona", isPresented: $showAccessMessage) {} message: {
            Text(accessMessage)
        }
    }

    private func checkAccess() async {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        let count: Int?
        if let uid = auth.currentUid {
            count = await PersonaCreationLedger.personasCreated(uid: uid, timeout: .seconds(6))
        } else {
            count = nil
        }
        guard !Task.isCancelled else { return }
        switch resolveCreatePersonaAccess(personasCreated: count, didConsumeFreeCreateLocally: usedCreation) {
        case .allowed:
            onCreate()
        case .alreadyCreated:
            PersonaCreationLedger.markFreeCreateConsumed()
            accessMessage = "You can create one custom persona. You've already used this creation, including if you created it during onboarding."
            showAccessMessage = true
        case .unavailable:
            accessMessage = "We couldn't check your creation allowance. Check your connection and try again."
            showAccessMessage = true
        }
    }
}
