import SwiftUI

struct ComposerView: View {
    @Binding var text: String
    let isStreaming: Bool
    @FocusState.Binding var focused: Bool
    let onSend: () -> Void
    let onCameraTap: () -> Void

    @Environment(Palette.self) private var palette

    private var trimmedIsEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canSend: Bool { !trimmedIsEmpty && !isStreaming }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Composer.cornerRadius, style: .continuous)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button(action: onCameraTap) {
                Image(systemName: "camera.fill")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .frame(width: Theme.Composer.buttonSize, height: Theme.Composer.buttonSize)
            }
            .padding(.leading, 4)
            .padding(.vertical, 4)
            .disabled(isStreaming)

            HStack(alignment: .bottom, spacing: 0) {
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
                fieldShape.fill(Theme.Ink.card)
            )
            .overlay(
                fieldShape.stroke(Theme.Ink.separator, lineWidth: 0.6)
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Theme.Ink.surface)
        .animation(.smooth(duration: 0.18), value: canSend)
    }
}

#if DEBUG
#Preview("Empty") {
    @Previewable @State var text = ""
    @Previewable @FocusState var focused: Bool
    VStack {
        Spacer()
        ComposerView(text: $text, isStreaming: false, focused: $focused, onSend: {}, onCameraTap: {})
    }
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Typed") {
    @Previewable @State var text = "okay but really, are penguins ok?"
    @Previewable @FocusState var focused: Bool
    VStack {
        Spacer()
        ComposerView(text: $text, isStreaming: false, focused: $focused, onSend: {}, onCameraTap: {})
    }
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Multiline") {
    @Previewable @State var text = """
    just thinking about how the past few days have felt slower than the rest of the year
    not in a bad way — kind of nice actually
    """
    @Previewable @FocusState var focused: Bool
    VStack {
        Spacer()
        ComposerView(text: $text, isStreaming: false, focused: $focused, onSend: {}, onCameraTap: {})
    }
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Streaming (disabled)") {
    @Previewable @State var text = "this should be locked while streaming"
    @Previewable @FocusState var focused: Bool
    VStack {
        Spacer()
        ComposerView(text: $text, isStreaming: true, focused: $focused, onSend: {}, onCameraTap: {})
    }
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
