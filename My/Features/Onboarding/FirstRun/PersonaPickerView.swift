import SwiftUI
import PersonalNetworking

struct PersonaPickerView: View {
    @Environment(PresetPersonaRepository.self) private var presets
    @Environment(FeatureFlags.self) private var featureFlags
    @Environment(Palette.self) private var palette
    let onPick: (PresetPersona) -> Void
    var onCreate: () -> Void = {}

    private let columns = [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                OnboardingHeader(
                    step: 2,
                    totalSteps: FirstRunStep.totalProgressSteps,
                    title: "Who do you want to talk to?",
                    subtitle: featureFlags.onboardingCustomPersonaEnabled
                        ? "Pick a ready-made persona to start chatting right away. Or create your own, now or later in Settings."
                        : "Pick someone to start chatting right away. You can create your own later in Settings."
                )
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(presets.presets) { preset in
                        card(preset)
                    }
                }
                if featureFlags.onboardingCustomPersonaEnabled {
                    CreatePersonaButton(onCreate: onCreate)
                        .padding(16)
                        .background(Theme.Ink.card, in: .rect(cornerRadius: 20))
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .softScrollEdges()
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .toolbarBackground(.hidden, for: .navigationBar)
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
    let presets = PresetPersona.bundledFallback
    NavigationStack {
        PersonaPickerView(onPick: { _ in })
            .environment(PresetPersonaRepository { presets })
            .environment(Palette())
            .environment(AuthService.preview())
            .environment(StoreKitService())
            .environment(FeatureFlags())
    }
    .preferredColorScheme(.dark)
}
#endif
