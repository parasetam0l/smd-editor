import SwiftUI
import WebKit

/// WKWebView-backed markdown preview.
///
/// Re-renders are debounced so typing stays smooth, the scroll position is
/// preserved across re-renders, and an injected user script bridges scroll
/// position with the source editor via `data-line` anchors (see
/// `ScrollSyncController`).
struct MarkdownPreview: NSViewRepresentable {
    var markdown: String
    var baseURL: URL?
    var theme: Theme = .system
    /// Off by default: a received document must not phone home just because
    /// it was opened. See `PreviewPage.contentSecurityPolicy`.
    var allowsRemoteImages: Bool = false
    /// Point size of the source editor; the page zooms by the same ratio so
    /// the two panes read at one size. See `TextSize`.
    var textSize: CGFloat = TextSize.standard
    var syncController: ScrollSyncController?
    var findController: FindController?

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        contentController.add(context.coordinator, name: "smarkdown")
        // The page's CSP gives the document no script, so the preview's own
        // bridge has to arrive as a user script: those are injected outside
        // the policy, main frame only.
        contentController.addUserScript(WKUserScript(source: PreviewPage.bridgeScript,
                                                     injectionTime: .atDocumentEnd,
                                                     forMainFrameOnly: true))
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
        webView.pageZoom = TextSize.previewZoom(for: textSize)
        context.coordinator.scheduleRender(markdown: markdown, baseURL: baseURL,
                                           theme: theme,
                                           allowsRemoteImages: allowsRemoteImages)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.syncController = syncController
        syncController?.webView = webView
        findController?.webView = webView
        // Zoom is applied here rather than through a reload: pageZoom rescales
        // the page that is already loaded, so a size step costs no re-render.
        let zoom = TextSize.previewZoom(for: textSize)
        if webView.pageZoom != zoom { webView.pageZoom = zoom }
        context.coordinator.scheduleRender(markdown: markdown, baseURL: baseURL,
                                           theme: theme,
                                           allowsRemoteImages: allowsRemoteImages)
    }

    static func dismantleNSView(_ webView: WKWebView, coordinator: Coordinator) {
        // The content controller retains the handler; a preview that goes
        // away must not leave it registered.
        webView.configuration.userContentController
            .removeScriptMessageHandler(forName: "smarkdown")
        webView.navigationDelegate = nil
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
        /// Set synchronously when a render is queued, so updateNSView right
        /// after makeNSView does not schedule the same load twice.
        private var pendingMarkdown: String?
        private var lastLoadedTheme: Theme?
        private var lastBaseURL: URL?
        private var lastLoadedRemoteImages: Bool?
        /// Set when we start a load ourselves; the navigation policy allows
        /// exactly one navigation per armed load and denies everything else.
        private var expectingInitialLoad = false

        func scheduleRender(markdown: String, baseURL: URL?, theme: Theme,
                            allowsRemoteImages: Bool) {
            // Skip redundant work when neither content nor theme changed.
            // The pending check is synchronous: updateNSView follows
            // makeNSView in the same turn, before the queued render task
            // runs, and would otherwise schedule the same load twice.
            if markdown == lastLoadedMarkdown, markdown == pendingMarkdown,
               theme == lastLoadedTheme, baseURL == lastBaseURL,
               allowsRemoteImages == lastLoadedRemoteImages, webView != nil {
                return
            }
            pendingMarkdown = markdown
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
                self?.render(markdown: markdown, baseURL: baseURL, theme: theme,
                             allowsRemoteImages: allowsRemoteImages)
            }
        }

        private func render(markdown: String, baseURL: URL?, theme: Theme,
                            allowsRemoteImages: Bool) {
            guard let webView else { return }
            let isFirstLoad = lastLoadedMarkdown == nil
            lastLoadedMarkdown = markdown
            lastLoadedTheme = theme
            lastLoadedRemoteImages = allowsRemoteImages
            lastBaseURL = baseURL
            let load = {
                self.expectingInitialLoad = true
                _ = webView.loadHTMLString(
                    PreviewPage.html(markdown: markdown, theme: theme,
                                     allowsRemoteImages: allowsRemoteImages),
                    baseURL: baseURL)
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
            guard message.name == "smarkdown",
                  message.frameInfo.isMainFrame,
                  let body = message.body as? [String: Any],
                  body["type"] as? String == "scroll",
                  let rawLine = body["line"] as? Int else { return }
            // The page is untrusted input even from ourselves: clamp the
            // line into a range the scroll sync can act on.
            let line = max(0, min(rawLine, 1_000_000))
            let nextLine = max(0, min((body["nextLine"] as? Int) ?? line, 1_000_000))
            let frac = (body["frac"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            syncController?.previewScrolled(toLine: line, nextLine: nextLine,
                                            frac: Double(frac))
        }

        // MARK: Link handling

        // Open links in the default browser; keep in-page anchors inside the
        // preview; deny everything that would navigate the page itself. The
        // document we loaded is the only navigation the preview accepts, so
        // script-driven or form navigations from raw HTML never run.
        func webView(_ webView: WKWebView,
                     decidePolicyFor navigationAction: WKNavigationAction,
                     decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if navigationAction.navigationType == .linkActivated,
               let url = navigationAction.request.url {
                let scheme = url.scheme?.lowercased()
                if let scheme, ["http", "https", "mailto"].contains(scheme) {
                    NSWorkspace.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
                // Scheme-less references are in-page anchors; a scheme the
                // page did not earn (javascript:, data:, file:) is dead.
                decisionHandler(scheme == nil ? .allow : .cancel)
                return
            }
            if navigationAction.navigationType == .other {
                // Navigations to the document's own URL are ours (Webkit may
                // issue a second one for the base URL); anything else that
                // would navigate the page is not.
                if navigationAction.request.url == lastBaseURL || expectingInitialLoad {
                    expectingInitialLoad = false
                    decisionHandler(.allow)
                } else {
                    decisionHandler(.cancel)
                }
                return
            }
            decisionHandler(.cancel)
        }

        /// A WebKit process crash leaves a blank page; reload the document
        /// we still hold instead of showing the reader an empty pane.
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard let markdown = lastLoadedMarkdown else { return }
            lastLoadedMarkdown = nil
            render(markdown: markdown, baseURL: lastBaseURL,
                   theme: lastLoadedTheme ?? .system,
                   allowsRemoteImages: lastLoadedRemoteImages ?? false)
        }
    }
}
