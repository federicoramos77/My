import SwiftUI

struct MessageBubbleView: View {
    let message: ChatMessage
    /// Kept for API stability — no tail in Dark/Ink palette.
    let isLastInRun: Bool
    var deliveryCaption: String? = nil
    var onRetry: (() -> Void)? = nil

    @Environment(Palette.self) private var palette
    @State private var decodedImage: UIImage?
    @State private var isZoomed: Bool = false

    private var isOutgoing: Bool { message.role == .user }

    var body: some View {
        HStack {
            if isOutgoing { Spacer(minLength: 60) }
            VStack(alignment: isOutgoing ? .trailing : .leading, spacing: 2) {
                bubble
                if let deliveryCaption {
                    captionView(deliveryCaption)
                }
            }
            if !isOutgoing { Spacer(minLength: 60) }
        }
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityActions {
            if deliveryCaption != nil, onRetry != nil {
                Button(ChatFailureCopy.retry, action: retry)
            }
        }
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

    @ViewBuilder
    private func captionView(_ caption: String) -> some View {
        if onRetry != nil {
            Button(action: retry) {
                (Text(verbatim: "\(caption) · ").foregroundStyle(.red)
                    + Text(ChatFailureCopy.retry).foregroundStyle(palette.accent))
                    .font(.caption2)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.red)
                .padding(.horizontal, 4)
        }
    }

    private func retry() {
        HapticFeedback.tap()
        onRetry?()
    }

    private var accessibilityLabel: String {
        let prefix = isOutgoing ? "You said" : "They said"
        let suffix = deliveryCaption != nil ? ", not delivered" : ""
        return "\(prefix): \(message.hasImage ? "photo" : message.text)\(suffix)"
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
            .opacity(message.status == .checking ? 0.85 : 1.0)
            .frame(maxWidth: Theme.Bubble.maxWidth, alignment: isOutgoing ? .trailing : .leading)
            .textSelection(.enabled)
    }

    private func imageBubble(image: UIImage) -> some View {
        // Square tile crops the portrait source; tap-to-zoom shows the
        // full uncropped frame via ZoomablePhotoContainer.
        let tileShape = RoundedRectangle(cornerRadius: Theme.Bubble.cornerRadius, style: .continuous)
        return Button {
            HapticFeedback.tap()
            isZoomed = true
        } label: {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 240, height: 240)
                .clipShape(tileShape)
                .overlay(tileShape.stroke(Theme.Ink.separator, lineWidth: 0.5))
                .contentShape(tileShape)
        }
        .buttonStyle(.plain)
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

#Preview("Sending & failed") {
    VStack(spacing: 6) {
        ForEach(ChatMessage.previewSendingFailedPair) { msg in
            MessageBubbleView(
                message: msg,
                isLastInRun: true,
                deliveryCaption: msg.status == .failed ? "Not delivered" : nil,
                onRetry: {}
            )
        }
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}

#Preview("Long text") {
    VStack(spacing: 6) {
        MessageBubbleView(
            message: ChatMessage(
                id: "l1", role: .assistant,
                text: "okay so picture this — you wake up early, the light is doing that golden thing through the blinds, and the only thing on your plate is a slow walk and a good book. nothing else. that's the kind of saturday i'd want for you.",
                createdAt: Date(), clientCreatedAt: Date(),
                status: .sent, meta: nil
            ),
            isLastInRun: true
        )
        MessageBubbleView(
            message: ChatMessage(
                id: "l2", role: .user,
                text: "okay i actually want this so badly now, planning it for the weekend",
                createdAt: Date(), clientCreatedAt: Date(),
                status: .sent, meta: nil
            ),
            isLastInRun: true
        )
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}

private let photoBubblePreviewJPEG: Data = PreviewSupport.gradientJPEG(
    size: CGSize(width: 480, height: 640),
    colors: [
        UIColor(red: 0.45, green: 0.30, blue: 0.55, alpha: 1),
        UIColor(red: 0.20, green: 0.18, blue: 0.30, alpha: 1),
    ]
)

#Preview("Photo bubble") {
    VStack(spacing: 6) {
        MessageBubbleView(
            message: ChatMessage(
                id: "p1", role: .assistant,
                text: "",
                createdAt: Date(), clientCreatedAt: Date(),
                status: .sent, meta: nil,
                imageData: photoBubblePreviewJPEG,
                imageMimeType: ChatMessage.defaultImageMimeType,
                imageScene: "stylized gradient"
            ),
            isLastInRun: true
        )
        MessageBubbleView(message: .previewOutgoing, isLastInRun: true)
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
