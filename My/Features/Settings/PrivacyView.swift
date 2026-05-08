import SwiftUI

struct PrivacyView: View {
    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section {
                    Text("My uses Firebase Anonymous Auth — no email or phone number is required, and your account is tied to this device only.")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .listRowBackground(Theme.Ink.card)
                }
                Section("What's stored") {
                    bullet("Your persona configuration (name, traits, appearance prompt).")
                    bullet("Your generated portrait, hosted in private storage.")
                    bullet("Your conversation history, used for context and continuity.")
                    bullet("Anonymized usage telemetry to keep the app healthy.")
                }
                Section("What's not stored") {
                    bullet("Your real name, contacts, photos, or location.")
                    bullet("Conversations from other apps.")
                }
                Section("Deletion") {
                    Text("Tap Delete all data in Settings to wipe your persona, portrait, and chat history. The action cannot be undone.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .listRowBackground(Theme.Ink.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("•")
                .foregroundStyle(Theme.Ink.textSecondary)
            Text(text)
                .font(.callout)
                .foregroundStyle(Theme.Ink.textPrimary)
        }
        .listRowBackground(Theme.Ink.card)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PrivacyView()
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
