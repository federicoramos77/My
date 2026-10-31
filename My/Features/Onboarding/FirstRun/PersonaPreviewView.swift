import SwiftUI
import PersonalNetworking

struct PersonaPreviewView: View {
    @Environment(FirstRunViewModel.self) private var vm
    @Environment(AuthService.self) private var auth
    @Environment(Palette.self) private var palette
    @State private var consentRequest: AIConsentRequest
    let preset: PresetPersona
    let onStarted: () -> Void

    @MainActor
    init(preset: PresetPersona, consentRequest: AIConsentRequest? = nil, onStarted: @escaping () -> Void) {
        self.preset = preset
        self.onStarted = onStarted
        _consentRequest = State(initialValue: consentRequest ?? AIConsentRequest())
    }

    private var isSelecting: Bool { vm.selectionPhase == .selecting }
    private var errorText: String? {
        if case .failed(let m) = vm.selectionPhase { return m }
        return nil
    }

    private var heroComposition: some View {
        NetworkImage(urlString: preset.fullBodyURL?.absoluteString ?? "")
            .aspectRatio(2.0 / 3.0, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(alignment: .bottomLeading) {
                NetworkImage(urlString: preset.headshotURL?.absoluteString ?? "")
                    .aspectRatio(1, contentMode: .fill)
                    .frame(width: 92, height: 92)
                    .clipShape(Circle())
                    .padding(5)
                    .background(Circle().fill(Theme.Ink.surface))
                    .shadow(color: palette.accent.opacity(0.45), radius: 16, x: 0, y: 0)
                    .shadow(color: .black.opacity(0.5), radius: 10, x: 0, y: 6)
                    .offset(x: -16, y: 16)
            }
            .shadow(color: palette.accentDeep.opacity(0.32), radius: 26, x: 0, y: 14)
            .padding(.horizontal, 32)
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                heroComposition

                VStack(spacing: 8) {
                    Text("Meet \(preset.displayName)")
                        .font(Theme.Typography.serif(size: 30, weight: .medium))
                        .foregroundStyle(Theme.Ink.textPrimary)
                    Text("\(preset.age)")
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
        .softScrollEdges()
        .scrollContentBackground(.hidden)
        .background(Theme.Ink.surface)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(
                title: errorText == nil ? "Start chatting" : "Try again",
                isLoading: isSelecting
            ) {
                consentRequest.perform(startChatting)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .background(Theme.Ink.surface)
        }
        .aiConsentPrompt(consentRequest)
    }

    private func startChatting() {
        Task {
            await vm.selectPreset(preset, uid: auth.currentUid ?? "anonymous")
            if vm.selectionPhase == .complete { onStarted() }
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

#Preview("Start chatting permission") {
    let consent = AIConsentStore(
        defaults: UserDefaults(suiteName: "persona.consent.preview.\(UUID().uuidString)")!,
        sync: { _ in }
    )
    let request = AIConsentRequest(consent: consent)
    request.perform {}
    return NavigationStack {
        PersonaPreviewView(preset: PresetPersona.bundledFallback[0], consentRequest: request, onStarted: {})
            .environment(FirstRunViewModel(
                personaService: PersonaService(backend: MockPersonaBackend()),
                personaRepository: PreviewSupport.personaRepo(persona: nil)
            ))
            .environment(AuthService.preview())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
