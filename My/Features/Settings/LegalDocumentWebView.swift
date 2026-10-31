import SwiftUI
@preconcurrency import WebKit

struct LegalDocumentWebView: UIViewRepresentable {
    let resourceName: String
    let accentHex: String

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView()
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        if #available(iOS 26, *) {
            webView.scrollView.topEdgeEffect.style = .soft
            webView.scrollView.bottomEdgeEffect.style = .soft
            webView.scrollView.leftEdgeEffect.style = .soft
            webView.scrollView.rightEdgeEffect.style = .soft
        }
        webView.overrideUserInterfaceStyle = .dark
        load(into: webView)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        load(into: webView)
    }

    private func load(into webView: WKWebView) {
        guard let url = htmlURL(),
              var html = try? String(contentsOf: url, encoding: .utf8)
        else { return }

        let darkOverride = """
        <style>
            :root {
                --text: #FFFFFF !important;
                --muted: rgba(255, 255, 255, 0.62) !important;
                --rule: rgba(255, 255, 255, 0.10) !important;
                --bg: #0A0A0B !important;
                --card: #1C1C1E !important;
                --accent: \(accentHex) !important;
            }
            html, body { background-color: #0A0A0B !important; color-scheme: dark; }
            .container {
                background-color: #1C1C1E !important;
                border-color: rgba(255, 255, 255, 0.10) !important;
            }
            h2 { border-bottom-color: rgba(255, 255, 255, 0.10) !important; }
            .controller, code {
                background: rgba(255, 255, 255, 0.04) !important;
                border-color: rgba(255, 255, 255, 0.10) !important;
            }
            footer { border-top-color: rgba(255, 255, 255, 0.10) !important; }
        </style>
        """

        if let headEnd = html.range(of: "</head>") {
            html.replaceSubrange(headEnd, with: darkOverride + "</head>")
        }

        webView.loadHTMLString(html, baseURL: url.deletingLastPathComponent())
    }

    private func htmlURL() -> URL? {
        Bundle.main.url(forResource: resourceName, withExtension: "html", subdirectory: "Legal")
            ?? Bundle.main.url(forResource: resourceName, withExtension: "html")
    }
}

extension Color {
    var legalDocumentHex: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(
            format: "#%02X%02X%02X",
            Int(round(max(0, min(1, r)) * 255)),
            Int(round(max(0, min(1, g)) * 255)),
            Int(round(max(0, min(1, b)) * 255))
        )
    }
}
