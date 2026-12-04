import SwiftUI
import WebKit

/// WKWebView-backed markdown preview.
///
/// Re-renders are debounced so typing stays smooth, and the scroll position
/// is preserved across re-renders so the view doesn't jump to the top.
struct MarkdownPreview: NSViewRepresentable {
    var markdown: String
    var baseURL: URL?

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeWebView()
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.scheduleRender(markdown: markdown, baseURL: baseURL)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        private weak var webView: WKWebView?
        private var renderTask: Task<Void, Never>?
        private var scrollYToRestore: CGFloat?

        func makeWebView() -> WKWebView {
            let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
            webView.navigationDelegate = self
            self.webView = webView
            return webView
        }

        func scheduleRender(markdown: String, baseURL: URL?) {
            renderTask?.cancel()
            renderTask = Task { @MainActor [weak self] in
                // Let typing settle before rebuilding the page.
                try? await Task.sleep(nanoseconds: 120_000_000)
                guard !Task.isCancelled else { return }
                self?.render(markdown: markdown, baseURL: baseURL)
            }
        }

        private func render(markdown: String, baseURL: URL?) {
            guard let webView else { return }
            // Remember where the reader is so we can restore it after the swap.
            webView.evaluateJavaScript("document.documentElement.scrollTop") { [weak self] result, _ in
                Task { @MainActor in
                    self?.scrollYToRestore = (result as? NSNumber).map { CGFloat($0.doubleValue) }
                    webView.loadHTMLString(PreviewPage.html(markdown: markdown), baseURL: baseURL)
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let y = scrollYToRestore, y > 0 else { return }
            scrollYToRestore = nil
            webView.evaluateJavaScript("window.scrollTo(0, \(y))")
        }

        // Open links in the default browser; keep in-page anchors inside the preview.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               ["http", "https", "mailto"].contains(scheme) {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }
    }
}
