import SwiftUI

struct ComposerView: View {
    @Binding var text: String
    let isStreaming: Bool
    let onSend: () -> Void
    let onCameraTap: () -> Void

    @FocusState private var focused: Bool
    @Environment(Palette.self) private var palette

    private var trimmedIsEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSend: Bool { !trimmedIsEmpty && !isStreaming }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            HStack(alignment: .bottom, spacing: 0) {
                Button(action: onCameraTap) {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.Ink.textSecondary)
                        .frame(width: Theme.Composer.buttonSize, height: Theme.Composer.buttonSize)
                }
                .padding(.leading, 4)
                .padding(.vertical, 4)
                .disabled(isStreaming)

                TextField(
                    "",
                    text: $text,
                    prompt: Text("Message").foregroundColor(Theme.Ink.placeholder),
                    axis: .vertical
                )
                    .focused($focused)
                    .lineLimit(1...5)
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.Ink.textPrimary)
                    .padding(.vertical, 8)
                    .padding(.leading, 6)
                    .padding(.trailing, 8)
                    .submitLabel(.send)
                if canSend {
                    Button(action: onSend) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(palette.onAccent)
                            .frame(width: Theme.Composer.buttonSize, height: Theme.Composer.buttonSize)
                            .background(Circle().fill(palette.accent))
                    }
                    .padding(4)
                    .transition(.scale(scale: 0.7).combined(with: .opacity))
                }
            }
            .background(
                Capsule().fill(Theme.Ink.card)
            )
            .overlay(
                Capsule().stroke(Theme.Ink.separator, lineWidth: 0.6)
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.Ink.surface)
        .animation(.smooth(duration: 0.18), value: canSend)
    }
}

#if DEBUG
private struct ComposerHarness: View {
    @State private var text = ""
    var body: some View {
        VStack {
            Spacer()
            ComposerView(text: $text, isStreaming: false, onSend: {}, onCameraTap: {})
        }
        .background(Theme.Ink.surface)
    }
}

#Preview {
    ComposerHarness()
        .environment(Palette())
        .preferredColorScheme(.dark)
}
#endif
