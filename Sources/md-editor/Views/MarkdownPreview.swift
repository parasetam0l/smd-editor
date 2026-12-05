import SwiftUI
import WebKit

/// WKWebView-backed markdown preview.
///
/// Re-renders are debounced so typing stays smooth, the scroll position is
/// preserved across re-renders, and an inline script bridges scroll position
/// with the source editor via `data-line` anchors (see `ScrollSyncController`).
struct MarkdownPreview: NSViewRepresentable {
    var markdown: String
    var baseURL: URL?
    var theme: Theme = .system
    var syncController: ScrollSyncController?
    var findController: FindController?

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "smd")
        configuration.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        // Suppress the default white flash while the themed page loads: draw no
        // opaque background and show a themed layer color until content paints.
        webView.setValue(false, forKey: "drawsBackground")
        webView.wantsLayer = true
        webView.layer?.backgroundColor = EditorPalette.current(theme).background.cgColor
        context.coordinator.webView = webView
        context.coordinator.syncController = syncController
        syncController?.webView = webView
        findController?.webView = webView
        // A mode switch may have shown the bar before this web view existed.
        if let findController, findController.isVisible, !findController.query.isEmpty {
            findController.recompute()
        }
        context.coordinator.scheduleRender(markdown: markdown, baseURL: baseURL, theme: theme)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.syncController = syncController
        syncController?.webView = webView
        findController?.webView = webView
        context.coordinator.scheduleRender(markdown: markdown, baseURL: baseURL, theme: theme)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        weak var webView: WKWebView?
        var syncController: ScrollSyncController?

        private var renderTask: Task<Void, Never>?
        private var scrollYToRestore: CGFloat?
        private var lastLoadedMarkdown: String?
        private var lastLoadedTheme: Theme?

        func scheduleRender(markdown: String, baseURL: URL?, theme: Theme) {
            // Skip redundant work when neither content nor theme changed.
            if markdown == lastLoadedMarkdown, theme == lastLoadedTheme, webView != nil {
                return
            }
            // Paint the themed backing color immediately so a recreated web
            // view never flashes white (dark mode) while the page loads.
            webView?.underPageBackgroundColor = EditorPalette.current(theme).background

            // First load is immediate; later edits are debounced.
            let isFirstLoad = lastLoadedMarkdown == nil
            renderTask?.cancel()
            let delay: UInt64 = isFirstLoad ? 0 : 120_000_000
            renderTask = Task { @MainActor [weak self] in
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: delay)
                    if Task.isCancelled { return }
                }
                self?.render(markdown: markdown, baseURL: baseURL, theme: theme)
            }
        }

        private func render(markdown: String, baseURL: URL?, theme: Theme) {
            guard let webView else { return }
            let isFirstLoad = lastLoadedMarkdown == nil
            lastLoadedMarkdown = markdown
            lastLoadedTheme = theme

            let load = {
                _ = webView.loadHTMLString(PreviewPage.html(markdown: markdown, theme: theme), baseURL: baseURL)
            }

            if isFirstLoad {
                load()
                return
            }
            // Remember where the reader is so we can restore it after the swap.
            webView.evaluateJavaScript("document.documentElement.scrollTop") { [weak self] result, _ in
                Task { @MainActor in
                    self?.scrollYToRestore = (result as? NSNumber).map { CGFloat($0.doubleValue) }
                    load()
                }
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard let y = scrollYToRestore, y > 0 else { return }
            scrollYToRestore = nil
            // Restoring scroll fires the page's scroll listener; keep that from
            // bouncing back into the editor.
            syncController?.suppressEcho(for: 0.5)
            webView.evaluateJavaScript("window.scrollTo(0, \(y))")
        }

        // MARK: WKScriptMessageHandler

        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.name == "smd",
                  let body = message.body as? [String: Any],
                  body["type"] as? String == "scroll",
                  let line = body["line"] as? Int else { return }
            let nextLine = (body["nextLine"] as? Int) ?? line
            let frac = (body["frac"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            syncController?.previewScrolled(toLine: line, nextLine: nextLine,
                                            frac: Double(frac))
        }

        // MARK: Link handling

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
