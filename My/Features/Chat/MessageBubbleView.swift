import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessage
    /// Kept for API stability — no tail in Dark/Ink palette.
    let isLastInRun: Bool

    @Environment(Palette.self) private var palette
    @State private var decodedImage: UIImage?
    @State private var isZoomed: Bool = false

    private var isOutgoing: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isOutgoing { Spacer(minLength: 60) }
            VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 2) {
                bubble
                if message.status == .failed {
                    Text("Not delivered")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .padding(.horizontal, 4)
                }
            }
            if !isOutgoing { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .task(id: message.id) {
            decodedImage = message.imageData.flatMap(UIImage.init(data:))
        }
        .fullScreenCover(isPresented: $isZoomed) {
            if let image = decodedImage {
                ZoomablePhotoContainer {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                }
            }
        }
    }

    private var accessibilityLabel: String {
        let prefix = isOutgoing ? "You said" : "They said"
        if message.hasImage {
            return "\(prefix): photo"
        }
        let suffix = message.status == .failed ? ", not delivered" : ""
        return "\(prefix): \(message.text)\(suffix)"
    }

    @ViewBuilder
    private var bubble: some View {
        if let image = decodedImage {
            imageBubble(image: image)
        } else {
            textBubble
        }
    }

    private var textBubble: some View {
        Text(message.text)
            .font(.system(size: 16))
            .foregroundStyle(isOutgoing ? palette.onAccent : Theme.Ink.textPrimary)
            .padding(.vertical, Theme.Bubble.verticalPadding)
            .padding(.horizontal, Theme.Bubble.horizontalPadding)
            .background(
                RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                    .fill(isOutgoing ? palette.accent : Theme.Ink.card)
            )
            .opacity(message.status == .sending ? 0.85 : 1.0)
            .frame(maxWidth: Theme.Bubble.maxWidth, alignment: isOutgoing ? .trailing : .leading)
            .textSelection(.enabled)
    }

    private func imageBubble(image: UIImage) -> some View {
        Button {
            HapticFeedback.tap()
            isZoomed = true
        } label: {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 240, height: 240 * imageAspect(image))
                .clipShape(RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
                        .stroke(Theme.Ink.separator, lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
    }

    private func imageAspect(_ image: UIImage) -> CGFloat {
        guard image.size.width > 0 else { return 1 }
        let ratio = image.size.height / image.size.width
        return min(max(ratio, 0.6), 1.7)
    }
}

#if DEBUG
#Preview("Conversation") {
    VStack(spacing: 6) {
        MessageBubbleView(message: .previewIncoming, isLastInRun: true)
        MessageBubbleView(message: .previewOutgoing, isLastInRun: true)
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
