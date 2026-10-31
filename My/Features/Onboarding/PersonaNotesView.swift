import SwiftUI

struct PersonaNotesView: View {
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
            step: OnboardingStep.notes.progressIndex,
            title: "Anything else?",
            subtitle: "Optional. Add a team \(input.gender.subjectPronoun) \(input.gender.verb("support", singular: "supports")), something \(input.gender.subjectPronoun) \(input.gender.verb("love", singular: "loves")), or a little quirk."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                TextEditor(text: $input.notes)
                    .softScrollEdges()
                    .focused($focused)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .frame(minHeight: 140)
                    .background(Theme.Ink.card)
                    .clipShape(.rect(cornerRadius: 14))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(Theme.Ink.separator, lineWidth: 0.6)
                    )
                    .overlay(alignment: .topLeading) {
                        if input.notes.isEmpty {
                            Text("Fan of Real Madrid… loves true crime podcasts… terrible at cooking…")
                                .font(.system(size: 16))
                                .foregroundStyle(Theme.Ink.placeholder)
                                .padding(.top, 20)
                                .padding(.leading, 16)
                                .allowsHitTesting(false)
                        }
                    }
                    .onChange(of: input.notes) { _, new in
                        // Count by UTF-16 units so the client cap matches the
                        // server's `notes.length > 280` check (JS .length is
                        // UTF-16) — otherwise 280 emoji pass here and the
                        // callable rejects them with invalid-argument.
                        if new.utf16.count > maxLength {
                            input.notes = Self.truncate(new, toUTF16Count: maxLength)
                        }
                        if moderationError != nil { moderationError = nil }
                    }

                if let moderationError {
                    Text(moderationError)
                        .font(.footnote)
                        .foregroundStyle(.red)
                }

                HStack {
                    Spacer()
                    // Show UTF-16 count to match the cap (and the server's
                    // length check) — for plain Latin text this equals the
                    // visible character count.
                    Text("\(input.notes.utf16.count)/\(maxLength)")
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
            // Optional step — Continue is never gated on content; moderation runs only when the note is non-empty.
            PrimaryButton(
                title: isChecking ? "Checking…" : "Continue",
                isEnabled: !isChecking,
                action: handleContinue
            )
        }
    }

    private func handleContinue() {
        focused = false
        let trimmed = vm.input.trimmedNotes
        guard !trimmed.isEmpty else {
            onNext()
            return
        }
        isChecking = true
        moderationError = nil
        Task {
            defer { isChecking = false }
            do {
                try await moderation.check(trimmed)
                onNext()
            } catch let ModerationError.flagged(categories) {
                HapticFeedback.error()
                moderationError = "This note can't be used"
                    + (categories.isEmpty ? "." : " (\(categories.joined(separator: ", "))).")
                    + " Please revise it and try again."
            } catch let error as AIConsentError {
                moderationError = error.localizedDescription
            } catch {
                // Fail open: don't block onboarding on a flaky moderation
                // round-trip — the server does its own filtering downstream.
                onNext()
            }
        }
    }

    /// Truncate `s` so its UTF-16 length is at most `limit`, peeling off whole
    /// Characters from the end so we never split a grapheme cluster.
    private static func truncate(_ s: String, toUTF16Count limit: Int) -> String {
        guard s.utf16.count > limit else { return s }
        var result = s
        while result.utf16.count > limit, !result.isEmpty {
            result.removeLast()
        }
        return result
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        PersonaNotesView(onNext: {})
            .environment(OnboardingViewModel.preview())
            .environment(ModerationService())
            .environment(Palette())
    }
    .preferredColorScheme(.dark)
}
#endif
