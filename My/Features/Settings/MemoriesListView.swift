import SwiftUI

/// Settings → Memories. Shows the (up-to-50) memories the persona currently
/// remembers about the user, lets the user toggle, edit, delete, or add
/// pinned memories. Mirrors the Settings sheet's row styling.
///
/// Cap behavior: manual adds are blocked once 50 enabled memories exist —
/// the user has to free a slot first. Auto-extracted candidates from chat
/// can still evict the lowest-importance memory; that path is silent.
struct MemoriesListView: View {
    @Environment(MemoryRepository.self) private var memories
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette

    @State private var showDeleteAllFirstConfirm = false
    @State private var showDeleteAllSecondConfirm = false
    @State private var showCreate = false
    @State private var pendingDelete: Memory?

    private var personaId: String { personaRepo.persona?.id ?? Persona.defaultId }

    var body: some View {
        let memoriesForPersona = memories.memories.filter { $0.personaId == personaId }
        let canAddManual = memories.canAddManual(personaId: personaId)

        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            List {
                introSection

                if memoriesForPersona.isEmpty {
                    emptyStateSection
                } else {
                    memoriesSection(memoriesForPersona)
                }

                addSection(canAddManual: canAddManual)

                if !memoriesForPersona.isEmpty {
                    deleteAllSection
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Memories")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .navigationDestination(isPresented: $showCreate) {
            EditMemoryView(mode: .create)
        }
        .confirmationDialog(
            "Delete all memories?",
            isPresented: $showDeleteAllFirstConfirm,
            titleVisibility: .visible
        ) {
            Button("Continue", role: .destructive) {
                showDeleteAllSecondConfirm = true
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your persona will forget everything you've shared.")
        }
        .alert("Forget everything?", isPresented: $showDeleteAllSecondConfirm) {
            Button("Forget all", role: .destructive) {
                HapticFeedback.warning()
                memories.deleteAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This is irreversible. New memories will need to be re-learned from chat.")
        }
        .confirmationDialog(
            pendingDelete.map { "Delete \"\($0.text)\"?" } ?? "Delete memory?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let id = pendingDelete?.id {
                    memories.delete(id: id)
                    HapticFeedback.warning()
                }
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        }
    }

    // MARK: - Sections

    private var introSection: some View {
        Section {
            Text("Your persona keeps up to \(MemoryRepository.cap) memories about you. The most important ones stick.")
                .font(.footnote)
                .foregroundStyle(Theme.Ink.textSecondary)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 14, trailing: 16))
        }
    }

    private var emptyStateSection: some View {
        Section {
            VStack(spacing: 8) {
                Image(systemName: "brain.head.profile")
                    .font(.system(size: 28, weight: .light))
                    .foregroundStyle(Theme.Ink.textTertiary)
                Text("No memories yet")
                    .font(.callout)
                    .foregroundStyle(Theme.Ink.textPrimary)
                Text("Things you mention in chat will appear here.")
                    .font(.footnote)
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .listRowBackground(Theme.Ink.card)
        }
    }

    private func memoriesSection(_ memoriesForPersona: [Memory]) -> some View {
        Section {
            ForEach(memoriesForPersona) { memory in
                NavigationLink {
                    EditMemoryView(mode: .edit(memory))
                } label: {
                    MemoryRow(memory: memory)
                }
                .listRowBackground(Theme.Ink.card)
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        pendingDelete = memory
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }
            }
        }
    }

    private func addSection(canAddManual: Bool) -> some View {
        Section {
            Button {
                if canAddManual {
                    HapticFeedback.tap()
                    showCreate = true
                }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "plus.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(canAddManual ? palette.accent : Theme.Ink.textTertiary)
                        .frame(width: 24)
                    Text(canAddManual ? "Add memory" : "Memory full — delete one to add")
                        .foregroundStyle(canAddManual ? Theme.Ink.textPrimary : Theme.Ink.textTertiary)
                    Spacer()
                }
            }
            .disabled(!canAddManual)
            .listRowBackground(Theme.Ink.card)
        }
    }

    private var deleteAllSection: some View {
        Section {
            Button(role: .destructive) {
                showDeleteAllFirstConfirm = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "trash")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.red)
                        .frame(width: 24)
                    Text("Delete all memories")
                        .foregroundStyle(.red)
                    Spacer()
                }
            }
            .listRowBackground(Theme.Ink.card)
        }
    }
}

// MARK: - Row

private struct MemoryRow: View {
    let memory: Memory

    @Environment(MemoryRepository.self) private var memories
    @Environment(Palette.self) private var palette

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(memory.text)
                    .font(.callout)
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack(spacing: 8) {
                    badge
                    Text("·").foregroundStyle(Theme.Ink.textTertiary)
                    Text(relativeUpdatedAt)
                }
                .font(.caption2)
                .foregroundStyle(Theme.Ink.textSecondary)
            }
            Spacer(minLength: 8)

            Toggle(
                "",
                isOn: Binding(
                    get: { memory.isEnabled },
                    set: { memories.setEnabled(id: memory.id, enabled: $0) }
                )
            )
            .labelsHidden()
            .tint(palette.accent)
        }
        .padding(.vertical, 4)
        .opacity(memory.isEnabled ? 1.0 : 0.55)
    }

    @ViewBuilder
    private var badge: some View {
        switch memory.source {
        case .user:
            HStack(spacing: 4) {
                Image(systemName: "star.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(palette.accent)
                Text("Pinned")
                    .foregroundStyle(Theme.Ink.textSecondary)
            }
        case .auto:
            HStack(spacing: 4) {
                ImportanceDots(value: memory.importance)
                Text("Auto")
                    .foregroundStyle(Theme.Ink.textSecondary)
            }
        }
    }

    private var relativeUpdatedAt: String {
        Self.relativeFormatter.localizedString(for: memory.updatedAt, relativeTo: .now)
    }
}

private struct ImportanceDots: View {
    /// Three-bucket projection of importance into ●●● / ●●○ / ●○○. Shows
    /// at-a-glance how core/identity-defining a memory is.
    let value: Double

    private var filled: Int {
        if value >= 0.75 { return 3 }
        if value >= 0.45 { return 2 }
        return 1
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(i < filled ? Theme.Ink.textSecondary : Theme.Ink.dim)
                    .frame(width: 5, height: 5)
            }
        }
    }
}

#if DEBUG
#Preview("Populated") {
    NavigationStack {
        MemoriesListView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewSet))
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    NavigationStack {
        MemoriesListView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo())
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Full at cap") {
    NavigationStack {
        MemoriesListView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(PreviewSupport.memoryRepo(seed: Memory.previewCapFiller(count: MemoryRepository.cap)))
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
