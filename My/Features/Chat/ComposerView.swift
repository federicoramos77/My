import SwiftUI

struct ComposerView: View {
    @Binding var text: String
    let isStreaming: Bool
    @Binding var focused: Bool
    let onSend: () -> Void
    let onCameraTap: () -> Void

    @Environment(Palette.self) private var palette

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Composer.cornerRadius, style: .continuous)
    }

    var body: some View {
        let canSend = !isStreaming && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        HStack(alignment: .bottom, spacing: 0) {
            Button(action: onCameraTap) {
                Label("Camera", systemImage: "camera")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(Theme.Ink.textSecondary)
                    .frame(width: Theme.Composer.buttonHitSize, height: Theme.Composer.buttonHitSize)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isStreaming)

            ComposerTextView(text: $text, isFocused: $focused, tint: palette.accent)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Message")
                            .font(.callout)
                            .foregroundStyle(Theme.Ink.placeholder)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 12)
                .padding(.trailing, canSend ? 4 : 16)

            if canSend {
                Button(action: onSend) {
                    Label("Send message", systemImage: "arrow.up")
                        .labelStyle(.iconOnly)
                        .font(.system(size: 14, weight: .heavy))
                        .foregroundStyle(palette.onAccent)
                        .frame(width: Theme.Composer.sendButtonSize, height: Theme.Composer.sendButtonSize)
                        .background(Circle().fill(palette.accent))
                        .frame(width: Theme.Composer.buttonHitSize, height: Theme.Composer.buttonHitSize)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
            }
        }
        .background(fieldShape.fill(Theme.Ink.card))
        .overlay(fieldShape.stroke(Theme.Ink.separator, lineWidth: 0.6))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            if #unavailable(iOS 26) {
                Theme.Ink.surface
            }
        }
        .animation(.smooth(duration: 0.18), value: canSend)
    }
}

#if DEBUG
#Preview("Empty") {
    @Previewable @State var text = ""
    @Previewable @State var focused = false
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
    @Previewable @State var focused = false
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
    @Previewable @State var focused = false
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
    @Previewable @State var focused = false
    VStack {
        Spacer()
        ComposerView(text: $text, isStreaming: true, focused: $focused, onSend: {}, onCameraTap: {})
    }
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
