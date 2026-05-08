#if DEBUG
import SwiftUI

/// DEBUG-only inspector for the persona's invented self-facts.
///
/// Self-facts are deliberately hidden from the user — there is no
/// production UI surface for them. This view exists so an engineer can
/// verify what the persona has committed to remembering about itself
/// across chats during local testing. It is NOT navigable from the
/// production app and the file is gated behind `#if DEBUG` to keep the
/// release binary clean.
///
/// Reach it from a SwiftUI `#Preview` block or by temporarily adding a
/// row to `SettingsSheet` inside `#if DEBUG`. Don't ship a permanent
/// entry point — that would defeat the privacy posture.
struct PersonaSelfFactsDebugView: View {
    @Environment(PersonaSelfFactRepository.self) private var repo
    @State private var confirmingClear = false

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            content
        }
        .navigationTitle("Persona self-facts (DEBUG)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(role: .destructive) {
                    confirmingClear = true
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(repo.facts.isEmpty)
            }
        }
        .alert(
            "Clear all self-facts?",
            isPresented: $confirmingClear
        ) {
            Button("Clear", role: .destructive) { repo.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Removes every self-fact from this device. The persona will start re-inventing details on the next conversation.")
        }
    }

    @ViewBuilder
    private var content: some View {
        if repo.facts.isEmpty {
            VStack(spacing: 8) {
                Text("No self-facts yet.")
                    .font(.callout)
                    .foregroundStyle(Theme.Ink.textSecondary)
                Text("Self-facts accumulate as the persona invents details about itself during chat.")
                    .font(.footnote)
                    .foregroundStyle(Theme.Ink.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
            }
        } else {
            List {
                ForEach(SelfFactKind.allCases, id: \.self) { kind in
                    let factsForKind = repo.facts.filter { $0.kind == kind }
                    if !factsForKind.isEmpty {
                        Section(kind.rawValue.capitalized) {
                            ForEach(factsForKind) { fact in
                                row(for: fact)
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func row(for fact: PersonaSelfFact) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(fact.text)
                .font(.callout)
                .foregroundStyle(Theme.Ink.textPrimary)
            HStack(spacing: 8) {
                Text("imp \(String(format: "%.2f", fact.importance))")
                Text("·")
                Text(fact.createdAt, style: .relative)
                if let turn = fact.firstMentionedInTurn {
                    Text("·")
                    Text("turn \(turn.prefix(6))")
                }
            }
            .font(.caption2)
            .foregroundStyle(Theme.Ink.textTertiary)
        }
        .padding(.vertical, 2)
        .listRowBackground(Theme.Ink.card)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) {
                repo.delete(id: fact.id)
            } label: {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

#Preview("Populated") {
    let container = PreviewSupport.makeContainer()
    let repo = PreviewSupport.personaSelfFactRepo(
        container: container,
        seed: PersonaSelfFact.previewSet
    )
    return NavigationStack {
        PersonaSelfFactsDebugView()
    }
    .environment(repo)
    .preferredColorScheme(.dark)
}

#Preview("Empty") {
    NavigationStack {
        PersonaSelfFactsDebugView()
    }
    .environment(PreviewSupport.personaSelfFactRepo())
    .preferredColorScheme(.dark)
}
#endif
