import SwiftUI

struct EditPersonaView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(\.dismiss) private var dismiss
    @Environment(Palette.self) private var palette

    @State private var displayName: String = ""

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section("Display name") {
                    TextField(
                        "",
                        text: $displayName,
                        prompt: Text("Name").foregroundColor(Theme.Ink.placeholder)
                    )
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .listRowBackground(Theme.Ink.card)
                }

                Section {
                    Text("Deeper persona changes (relationship, voice, appearance) will require regenerating their portrait. Available once the backend is wired.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .listRowBackground(Theme.Ink.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Edit persona")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Save") { save() }
                    .disabled(!canSave)
                    .fontWeight(.semibold)
                    .foregroundStyle(canSave ? palette.accent : Theme.Ink.textTertiary)
            }
        }
        .onAppear {
            displayName = personaRepo.persona?.displayName ?? ""
        }
    }

    /// Save is gated behind a future `updatePersona` callable. Until that's
    /// wired, the field is editable as a preview but Save is disabled.
    private var canSave: Bool { false }

    private func save() {
        HapticFeedback.success()
        dismiss()
    }
}

#if DEBUG
#Preview("Loaded persona") {
    NavigationStack {
        EditPersonaView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("No persona") {
    NavigationStack {
        EditPersonaView()
    }
    .environment(PreviewSupport.personaRepo(persona: nil))
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
