import AppKit
import WebKit
import UniformTypeIdentifiers

/// Exports the rendered markdown to HTML / PDF, and prints it.
///
/// PDF and print render through a temporary offscreen `WKWebView`. That view
/// holds the same untrusted markup as the preview, so it gets the same policy:
/// only the initial load may navigate, and a failed load fails the command
/// instead of leaving a continuation suspended forever.
@MainActor
enum Exporter {
    /// Exports honour the same privacy setting as the preview: if the reader
    /// has allowed remote images, the exported artefact keeps them; otherwise
    /// it is self-contained.
    private static var allowsRemoteImages: Bool {
        UserDefaults.standard.bool(forKey: "loadRemoteImages")
    }

    static func exportHTML(markdown: String, theme: Theme, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = "\(suggestedName).html"
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                // The panel confirmed this exact path, extension included.
                try PreviewPage.html(markdown: markdown, theme: theme,
                                     allowsRemoteImages: allowsRemoteImages)
                    .write(to: url, atomically: true, encoding: .utf8)
            } catch {
                presentError(error)
            }
        }
    }

    static func exportPDF(markdown: String, theme: Theme, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(suggestedName).pdf"
        panel.isExtensionHidden = false
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            Task { @MainActor in
                await writePDF(to: url,
                               html: PreviewPage.html(markdown: markdown, theme: theme,
                                                      allowsRemoteImages: allowsRemoteImages))
            }
        }
    }

    static func print(markdown: String, theme: Theme) {
        Task { @MainActor in
            guard let webView = await loadOffscreen(
                PreviewPage.html(markdown: markdown, theme: theme,
                                 allowsRemoteImages: allowsRemoteImages)
            ) else {
                presentError(ExportError.renderFailed)
                return
            }
            let operation = webView.printOperation(with: NSPrintInfo.shared)
            operation.showsPrintPanel = true
            operation.run()
            _ = webView // keep alive while the (synchronous) panel runs
        }
    }

    // MARK: - Internals

    private static func writePDF(to url: URL, html: String) async {
        guard let webView = await loadOffscreen(html) else {
            presentError(ExportError.renderFailed)
            return
        }
        let data: Data? = await withCheckedContinuation { continuation in
            webView.createPDF(configuration: WKPDFConfiguration()) { result in
                switch result {
                case .success(let pdf): continuation.resume(returning: pdf)
                case .failure: continuation.resume(returning: nil)
                }
            }
        }
        guard let data else {
            presentError(ExportError.renderFailed)
            return
        }
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            presentError(error)
        }
        _ = webView
    }

    private static func loadOffscreen(_ html: String) async -> WKWebView? {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 816, height: 1056))
        let delegate = LoadDelegate()
        webView.navigationDelegate = delegate
        return await withCheckedContinuation { continuation in
            delegate.begin(webView) { [weak webView] loaded in
                // Captured by the completion the delegate holds, so the
                // delegate cannot deallocate before it reports.
                _ = delegate
                continuation.resume(returning: loaded ? webView : nil)
            }
            webView.loadHTMLString(html, baseURL: nil)
        }
    }

    private static func presentError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Export failed"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }
}

private enum ExportError: LocalizedError {
    case renderFailed

    var errorDescription: String? {
        "The document could not be rendered, so nothing was written."
    }
}

/// Loads one document into an offscreen web view and reports exactly once:
/// success, a real failure, or cancellation. It also refuses to navigate the
/// view anywhere except the document we handed it, so a `<meta refresh>` in a
/// received file cannot swap the page that is about to be exported.
private final class LoadDelegate: NSObject, WKNavigationDelegate {
    private var completion: ((Bool) -> Void)?
    private weak var webView: WKWebView?

    func begin(_ webView: WKWebView, completion: @escaping (Bool) -> Void) {
        self.webView = webView
        self.completion = completion
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let url = navigationAction.request.url
        if navigationAction.navigationType == .other,
           url == nil || url?.scheme == "about" {
            decisionHandler(.allow)
            return
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finish(true)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        finish(failureIsReal(error))
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        finish(failureIsReal(error))
    }

    /// WebKit reports a denied subresource policy as a failed navigation in
    /// some versions; that is our own `cancel`, not a broken document.
    private func failureIsReal(_ error: Error) -> Bool {
        let error = error as NSError
        if error.domain == NSURLErrorDomain, error.code == NSURLErrorCancelled {
            return false
        }
        if error.domain == "WebKitErrorDomain", error.code == 102 {
            return false
        }
        return true
    }

    private func finish(_ loaded: Bool) {
        guard let completion else { return }
        self.completion = nil
        webView?.navigationDelegate = nil
        webView = nil
        completion(loaded)
    }
}
