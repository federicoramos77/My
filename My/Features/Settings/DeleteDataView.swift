import SwiftUI

struct DeleteDataView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(ChatRepository.self) private var chatRepo
    @Environment(MemoryRepository.self) private var memoryRepo
    @Environment(PersonaSelfFactRepository.self) private var personaSelfFactRepo
    @Environment(PendingPersonaJobStore.self) private var pendingJobStore
    @Environment(\.dismiss) private var dismiss

    @State private var showFirstConfirm = false
    @State private var showSecondConfirm = false
    @State private var isDeleting = false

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
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Delete data")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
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
    }

    private func performDelete() {
        isDeleting = true
        HapticFeedback.warning()
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            personaRepo.resetForDelete()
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
    let pendingJobStore = PendingPersonaJobStore(container: container)
    return NavigationStack {
        DeleteDataView()
    }
    .environment(personaRepo)
    .environment(chatRepo)
    .environment(memoryRepo)
    .environment(personaSelfFactRepo)
    .environment(pendingJobStore)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
