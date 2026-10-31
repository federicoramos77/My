import SwiftUI

struct PersonaAppearanceView: View {
    @Environment(OnboardingViewModel.self) private var vm
    @Environment(ModerationService.self) private var moderation
    @FocusState private var focused: Bool
    @State private var isChecking = false
    @State private var moderationError: String?
    let onNext: () -> Void

    private let maxLength = 280

    var body: some View {
        @Bindable var input = vm.input
        OnboardingScreen(
            step: OnboardingStep.appearance.progressIndex,
            title: "What \(input.gender.questionAuxiliary) \(input.gender.subjectPronoun) look like?",
            subtitle: "Describe \(input.gender.objectPronoun). We'll generate \(input.gender.possessivePronoun) portrait."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $input.appearancePrompt)
                    .softScrollEdges()
                    .focused($focused)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 160)
                    .background(Theme.Ink.card)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Theme.Ink.separator, lineWidth: 0.6)
                    )
                    .overlay(alignment: .topLeading) {
                        if input.appearancePrompt.isEmpty {
                            Text("Brown hair, soft smile, freckles…")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.Ink.placeholder)
                                .padding(.top, 20)
                                .padding(.leading, 16)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: input.appearancePrompt) { _, new in
                        if new.count > maxLength {
                            input.appearancePrompt = String(new.prefix(maxLength))
                        }
                        // Stale moderation result — let the user edit and retry.
                        if moderationError != nil { moderationError = nil }
                    }

                if let moderationError {
                    Text(moderationError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                HStack {
                    Label("Don't describe real people or minors.", systemImage: "info.circle")
                        .font(.caption)
                        .foregroundStyle(Theme.Ink.textSecondary)
                    Spacer()
                    Text("\(input.appearancePrompt.count)/\(maxLength)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.Ink.textTertiary)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    focused = true
                }
            }
        } footer: {
            PrimaryButton(
                title: isChecking ? "Checking…" : "Continue",
                isEnabled: canProceed && !isChecking,
                action: handleContinue
            )
        }
    }

    private var canProceed: Bool {
        vm.input.trimmedAppearance.count >= 12
    }

    private func handleContinue() {
        focused = false
        isChecking = true
        moderationError = nil
        Task {
            defer { isChecking = false }
            do {
                try await moderation.check(vm.input.trimmedAppearance)
                onNext()
            } catch let ModerationError.flagged(categories) {
                HapticFeedback.error()
                moderationError = "This description can't be used"
                    + (categories.isEmpty ? "." : " (\(categories.joined(separator: ", "))).")
                    + " Please revise it and try again."
            } catch {
                // Fail open: don't block onboarding on a flaky moderation
                // round-trip — the server-side persona generator does its
                // own safety filtering downstream.
                onNext()
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaAppearanceView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(ModerationService())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
