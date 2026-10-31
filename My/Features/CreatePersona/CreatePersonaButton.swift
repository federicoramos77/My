import SwiftUI

/// Shared entry point so onboarding and Settings use the same creation allowance.
struct CreatePersonaButton: View {
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @Environment(StoreKitService.self) private var storeKit
    @AppStorage(PersonaCreationLedger.didConsumeFreeCreateKey) private var usedCreation = false
    @State private var isChecking = false
    @State private var showAccessMessage = false
    @State private var accessMessage = ""
    @State private var showPaywall = false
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
                    Text(usedCreation && !storeKit.isSubscribed ? "Subscribe to create more" : "Create your own")
                        .font(.body.weight(.medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text("Create a persona that’s uniquely yours.")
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
        .disabled(isChecking)
        .alert("Custom persona", isPresented: $showAccessMessage) {} message: {
            Text(accessMessage)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    private func checkAccess() async {
        guard !isChecking else { return }
        guard AIConsentStore.shared.isGranted else {
            accessMessage = AIConsentError.permissionRequired.localizedDescription
            showAccessMessage = true
            return
        }
        if usedCreation && !storeKit.isSubscribed {
            showPaywall = true
            return
        }
        isChecking = true
        defer { isChecking = false }
        let count: Int?
        if let uid = auth.currentUid {
            count = await PersonaCreationLedger.personasCreated(uid: uid, timeout: .seconds(6))
        } else {
            count = nil
        }
        guard !Task.isCancelled else { return }
        switch resolveCreatePersonaAccess(personasCreated: count, didConsumeFreeCreateLocally: usedCreation, isSubscribed: storeKit.isSubscribed) {
        case .allowed:
            onCreate()
        case .alreadyCreated:
            PersonaCreationLedger.markFreeCreateConsumed()
            showPaywall = true
        case .unavailable:
            accessMessage = "We couldn't check your creation allowance. Check your connection and try again."
            showAccessMessage = true
        }
    }
}
