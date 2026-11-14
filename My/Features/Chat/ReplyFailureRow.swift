import SwiftUI

struct ReplyFailureRow: View {
    let text: String
    let onTryAgain: (() -> Void)?

    @Environment(Palette.self) private var palette

    var body: some View {
        HStack {
            if let onTryAgain {
                Button {
                    HapticFeedback.tap()
                    onTryAgain()
                } label: {
                    (Text(verbatim: "\(text) · ").foregroundStyle(.red)
                        + Text(ChatFailureCopy.tryAgain).foregroundStyle(palette.accent))
                        .font(.footnote)
                        .multilineTextAlignment(.leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(text)
                .accessibilityHint(ChatFailureCopy.tryAgain)
            } else {
                Text(text)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }
}

#if DEBUG
#Preview("Reply failure") {
    VStack(spacing: 12) {
        ReplyFailureRow(text: "Maya couldn't reply", onTryAgain: {})
        ReplyFailureRow(text: "Maya is taking a break. Try again tomorrow.", onTryAgain: nil)
    }
    .padding(.vertical, 24)
    .background(Theme.Ink.surface)
    .environment(Palette())
    .preferredColorScheme(.dark)
}
#endif
