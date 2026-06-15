import SwiftUI
import PersonalNetworking

struct PersonaPreviewView: View {
    @Environment(FirstRunViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    let preset: PresetPersona
    let onStarted: () -> Void

    private var isSelecting: Bool { vm.selectionPhase == .selecting }
    private var errorText: String? {
        if case .failed(let m) = vm.selectionPhase { return m }
        return nil
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                NetworkImage(urlString: preset.fullBodyURL?.absoluteString ?? "")
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .frame(maxWidth: .infinity)
                    .frame(height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 24))

                VStack(spacing: 8) {
                    Text("Meet \(preset.displayName)")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text("\(preset.age) · \(preset.relationship.label)")
                        .font(.callout)
                        .foregroundStyle(Theme.Ink.textSecondary)
                    Text(preset.gridTagline)
                        .font(.body)
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.top, 4)
                }

                FlowChips(items: preset.personalityTraits + preset.interests)

                if let errorText {
                    Text(errorText)
                        .font(.footnote)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .toolbarBackground(Theme.Ink.surface, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(
                title: errorText == nil ? "Start chatting" : "Try again",
                isLoading: isSelecting
            ) {
                Task {
                    await vm.selectPreset(preset, uid: auth.currentUid ?? "anonymous")
                    if vm.selectionPhase == .complete { onStarted() }
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .background(Theme.Ink.surface)
        }
    }
}

/// Simple wrapping chip row for traits/interests (display-only, no selection).
/// No equivalent exists in the codebase — `StringChips` requires a `Binding<Set<String>>`
/// for selection state, which is not needed here.
private struct FlowChips: View {
    let items: [String]

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items.prefix(8), id: \.self) { item in
                Text(item)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Theme.Ink.card)
                    .clipShape(.capsule)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaPreviewView(preset: PresetPersona.bundledFallback[0], onStarted: {})
            .environment(FirstRunViewModel(
                personaService: PersonaService(backend: MockPersonaBackend()),
                personaRepository: {
                    let store = PersonaStore(container: ChatStore.makeInMemoryContainer())
                    return PersonaRepository(store: store)
                }()
            ))
            .environment(AuthService.preview())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
