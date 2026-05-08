import SwiftUI

struct AboutView: View {
    private var appVersion: String {
        let dict = Bundle.main.infoDictionary
        let version = dict?["CFBundleShortVersionString"] as? String ?? "—"
        let build = dict?["CFBundleVersion"] as? String ?? "—"
        return "\(version) (\(build))"
    }

    var body: some View {
        ZStack {
            Theme.Ink.surface.ignoresSafeArea()
            Form {
                Section {
                    LabeledContent("Version", value: appVersion)
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .listRowBackground(Theme.Ink.card)
                    LabeledContent("Made by", value: "Federico")
                        .foregroundStyle(Theme.Ink.textPrimary)
                        .listRowBackground(Theme.Ink.card)
                }
                Section {
                    Text("My is an experimental companion app. The persona you create is a simulation, not a real person, and conversations are processed by AI.")
                        .font(.footnote)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .listRowBackground(Theme.Ink.card)
                }
            }
            .scrollContentBackground(.hidden)
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AboutView()
    }
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
