import SwiftUI
import PersonalDiagnostics

struct DeleteDataView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(ChatRepository.self) private var chatRepo
    @Environment(ChatTurnCoordinator.self) private var chatTurns
    @Environment(MemoryRepository.self) private var memoryRepo
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFactRepo
    @Environment(PendingPersonaJobStore.self) private var pendingJobStore
    @Environment(PersonaService.self) private var personaService
    @Environment(AuthService.self) private var auth
    @Environment(\.dismiss) private var dismiss

    @State private var showFirstConfirm = false
    @State private var showSecondConfirm = false
    @State private var isDeleting = false
    @State private var deleteError: String?

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section {
                    Text("Deleting will erase your persona, their portrait, and all conversation history from this device. The persona cannot be recovered — you'll start over from onboarding.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .listRowBackground(Theme.Ink.card)
                }
                Section {
                    Button(role: .destructive) {
                        showFirstConfirm = true
                    } label: {
                        HStack {
                            Spacer()
                            if isDeleting {
                                ProgressView()
                            } else {
                                Text("Delete all data")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.red)
                            }
                            Spacer()
                        }
                    }
                    .disabled(isDeleting)
                    .listRowBackground(Theme.Ink.card)
                }
            }
            .softScrollEdges()
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Delete data")
        .navigationBarTitleDisplayMode(.inline)
        .appNavigationBarBackground()
        .confirmationDialog(
            "Delete persona, portrait, and history?",
            isPresented: $showFirstConfirm,
            titleVisibility: .visible
        ) {
            Button("Continue", role: .destructive) {
                showSecondConfirm = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is irreversible. You'll be returned to onboarding.")
        }
        .alert("Are you absolutely sure?", isPresented: $showSecondConfirm) {
            Button("Delete everything", role: .destructive) {
                performDelete()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Tap Delete everything to confirm.")
        }
        .alert(
            "Couldn't delete all data",
            isPresented: Binding(
                get: { deleteError != nil },
                set: { if !$0 { deleteError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(deleteError ?? "")
        }
    }

    private func performDelete() {
        guard let uid = auth.currentUid else {
            deleteError = "You're not signed in. Try again."
            return
        }
        isDeleting = true
        HapticFeedback.warning()
        // A debounce or kickoff retry firing during the wipe would recreate
        // server state for the turn it sends.
        chatTurns.cancelAll()
        Task { @MainActor in
            // Server-side wipe must complete before the local SwiftData reset:
            // otherwise the next onboarding's persona-doc listener fires from
            // local cache with the previous persona's fields and surfaces it
            // as the "newly created" persona.
            do {
                try await personaService.deleteUserData(uid: uid)
                try await PersonalDiagnostics.removeStoredDiagnostics()
            } catch {
                deleteError = error.localizedDescription
                isDeleting = false
                await chatTurns.reconcile()
                return
            }
            personaRepo.resetForDelete()
            chatTurns.cancelAll()
            chatRepo.deleteAllLocalMessages()
            memoryRepo.resetForDelete()
            personaSelfFactRepo.resetForDelete()
            pendingJobStore.resetForDelete()
            isDeleting = false
            dismiss()
        }
    }
}

#if DEBUG
#Preview("Idle") {
    let container = PreviewSupport.makeContainer()
    let personaRepo = PreviewSupport.personaRepo(container: container)
    let memoryRepo = PreviewSupport.memoryRepo(container: container, seed: Memory.previewSet)
    let personaSelfFactRepo = PreviewSupport.personaSelfFactRepo(container: container)
    let chatRepo = PreviewSupport.chatRepo(
        container: container,
        memories: memoryRepo,
        personaSelfFacts: personaSelfFactRepo,
        seed: ChatMessage.previewConversation
    )
    let chatTurns = PreviewSupport.chatTurns(
        chat: chatRepo,
        persona: personaRepo,
        memories: memoryRepo,
        personaSelfFacts: personaSelfFactRepo
    )
    let pendingJobStore = PendingPersonaJobStore(container: container)
    return NavigationStack {
        DeleteDataView()
    }
    .environment(personaRepo)
    .environment(chatRepo)
    .environment(chatTurns)
    .environment(memoryRepo)
    .environment(personaSelfFactRepo)
    .environment(pendingJobStore)
    .environment(PersonaService(backend: MockPersonaBackend()))
    .environment(AuthService.preview())
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
