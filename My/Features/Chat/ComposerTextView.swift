import SwiftUI
import UIKit

/// Owns the UITextView so a send can clear it while it keeps focus, the way
/// messaging apps let you send bubble after bubble.
struct ComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    let tint: Color
    var maxLines = 5

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .callout)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = UIColor(Theme.Ink.textPrimary)
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .send
        view.isScrollEnabled = false
        view.accessibilityLabel = String(localized: "Message")
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        view.tintColor = UIColor(tint)
        if view.text != text {
            context.coordinator.isApplyingBinding = true
            view.unmarkText()
            view.text = text
            context.coordinator.isApplyingBinding = false
        }
        if isFocused, !view.isFirstResponder, view.window != nil {
            view.becomeFirstResponder()
        } else if !isFocused, view.isFirstResponder {
            view.resignFirstResponder()
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let contentHeight = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let lineHeight = (view.font ?? .preferredFont(forTextStyle: .callout)).lineHeight
        let maxHeight = (lineHeight * CGFloat(maxLines)).rounded(.up)
        view.isScrollEnabled = contentHeight > maxHeight
        return CGSize(width: width, height: min(contentHeight, maxHeight))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ComposerTextView
        var isApplyingBinding = false

        init(parent: ComposerTextView) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            guard !isApplyingBinding else { return }
            parent.text = textView.text
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            if parent.isFocused { parent.isFocused = false }
        }
    }
}
