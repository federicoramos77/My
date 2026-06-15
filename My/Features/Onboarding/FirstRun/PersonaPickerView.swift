import SwiftUI
import PersonalNetworking

struct PersonaPickerView: View {
    @Environment(PresetPersonaRepository.self) private var presets
    @Environment(Palette.self) private var palette
    let onPick: (PresetPersona) -> Void

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                OnboardingHeader(
                    step: 2,
                    totalSteps: FirstRunStep.totalProgressSteps,
                    title: "Who do you want to talk to?",
                    subtitle: "Pick someone to start. You can create your own later in Settings."
                )
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(presets.presets) { preset in
                        card(preset)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await presets.load() }
    }

    private func card(_ preset: PresetPersona) -> some View {
        Button {
            HapticFeedback.tap()
            onPick(preset)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                NetworkImage(urlString: preset.headshotURL?.absoluteString ?? "")
                    .aspectRatio(1, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text(preset.displayName)
                        .font(Theme.Typography.serif(size: 19, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text(preset.gridTagline)
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .background(Theme.Ink.card)
            .clipShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaPickerView(onPick: { _ in })
            .environment(PresetPersonaRepository { PresetPersona.bundledFallback })
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
