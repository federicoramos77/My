import SwiftUI

/// Working-copy editor for a single memory. Two modes: `.create` (manual
/// add, pinned at importance 1.0) and `.edit` (text-only changes; importance
/// and source are immutable through the UI).
struct EditMemoryView: View {
    enum Mode {
        case create
        case edit(Memory)
    }

    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @Environment(\.dismiss) private var dismiss

    let mode: Mode

    @State private var draftText: String

    init(mode: Mode) {
        self.mode = mode
        let initial: String
        if case .edit(let memory) = mode { initial = memory.text } else { initial = "" }
        _draftText = State(initialValue: initial)
    }

    private var personaId: String { personaRepo.persona?.id ?? Persona.defaultId }

    private var trimmed: String {
        draftText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var canSave: Bool {
        guard !trimmed.isEmpty else { return false }
        switch mode {
        case .create:
            return memories.canAddManual(personaId: personaId)
        case .edit(let original):
            return trimmed != original.text
        }
    }

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section("Memory") {
                    TextField(
                        "",
                        text: $draftText,
                        prompt: Text("e.g. Lives in Lisbon").foregroundColor(Theme.Ink.placeholder),
                        axis: .vertical
                    )
                    .textInputAutocapitalization(.sentences)
                    .autocorrectionDisabled(false)
                    .lineLimit(2...6)
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .listRowBackground(Theme.Ink.card)
                }

                Section {
                    Text(footerText)
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .listRowBackground(Theme.Ink.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle(navTitle)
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
    }

    // MARK: - Helpers

    private var navTitle: String {
        switch mode {
        case .create: return "Add memory"
        case .edit: return "Edit memory"
        }
    }

    private var footerText: String {
        switch mode {
        case .create:
            return "Memories you add here are pinned — auto-extracted facts from chat won't overwrite them."
        case .edit(let memory):
            return memory.source == .user
                ? "Pinned memory — won't be evicted by auto-extracted facts from chat."
                : "Auto-extracted from chat. Editing the text won't change its importance."
        }
    }

    private func save() {
        switch mode {
        case .create:
            let result = memories.addUserMemory(text: trimmed, personaId: personaId)
            if case .inserted = result {
                HapticFeedback.success()
                dismiss()
            } else {
                HapticFeedback.warning()
            }
        case .edit(let memory):
            memories.updateText(id: memory.id, newText: trimmed)
            HapticFeedback.success()
            dismiss()
        }
    }
}

#if DEBUG
#Preview("Create") {
    NavigationStack {
        EditMemoryView(mode: .create)
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo())
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Edit pinned") {
    NavigationStack {
        EditMemoryView(mode: .edit(.previewUserPinned))
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Edit auto") {
    NavigationStack {
        EditMemoryView(mode: .edit(.previewAutoHigh))
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Create at cap") {
    NavigationStack {
        EditMemoryView(mode: .create)
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewCapFiller(count: MemoryRepository.cap)))
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
