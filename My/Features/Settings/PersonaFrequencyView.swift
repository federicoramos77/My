import SwiftUI

struct PersonaFrequencyView: View {
    @Environment(PersonaRepository.self) private var personaRepo
    @Environment(Palette.self) private var palette
    @State private var showSaveError = false

    var body: some View {
        List {
            if let persona = personaRepo.persona {
                Section {
                    ForEach(TextingFrequency.allCases) { frequency in
                        Button {
                            select(frequency)
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(frequency.label)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(Theme.Ink.textPrimary)
                                    Text(frequency.hint)
                                        .font(.footnote)
                                        .foregroundStyle(Theme.Ink.textSecondary)
                                }
                                Spacer()
                                if persona.textingFrequency == frequency {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(palette.accent)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.vertical, 4)
                            .contentShape(.rect)
                        }
                        .accessibilityAddTraits(persona.textingFrequency == frequency ? .isSelected : [])
                        .listRowBackground(Theme.Ink.card)
                    }
                } header: {
                    Text("How often \(persona.displayName) texts first")
                } footer: {
                    Text("Choose the pace that feels right for you. You can always start a conversation yourself.")
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .softScrollEdges()
        .navigationTitle("Texting frequency")
        .navigationBarTitleDisplayMode(.inline)
        .appNavigationBarBackground()
        .alert("Couldn't save your preference", isPresented: $showSaveError) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Please try again.")
        }
    }

    private func select(_ frequency: TextingFrequency) {
        do {
            try personaRepo.updateTextingFrequency(frequency)
            HapticFeedback.tap()
        } catch {
            showSaveError = true
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaFrequencyView()
    }
    .environment(PreviewSupport.personaRepo())
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
