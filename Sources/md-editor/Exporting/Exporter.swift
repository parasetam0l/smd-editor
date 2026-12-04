import AppKit
import WebKit
import UniformTypeIdentifiers

/// Exports the rendered markdown to HTML / PDF, and prints it.
///
/// PDF and print render through a temporary offscreen `WKWebView` so they work
/// regardless of which view mode is active. The web view and its navigation
/// delegate are kept alive in the enclosing async frame across suspension so
/// they are not deallocated before loading finishes.
@MainActor
enum Exporter {
    static func exportHTML(markdown: String, theme: Theme, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.html]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let destination = url.pathExtension.isEmpty ? url.appendingPathExtension("html") : url
            do {
                try PreviewPage.html(markdown: markdown, theme: theme)
                    .write(to: destination, atomically: true, encoding: .utf8)
            } catch {
                presentError(error)
            }
        }
    }

    static func exportPDF(markdown: String, theme: Theme, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = suggestedName
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let destination = url.pathExtension.isEmpty ? url.appendingPathExtension("pdf") : url
            Task { @MainActor in
                await writePDF(to: destination, html: PreviewPage.html(markdown: markdown, theme: theme))
            }
        }
    }

    static func print(markdown: String, theme: Theme) {
        Task { @MainActor in
            guard let webView = await loadOffscreen(PreviewPage.html(markdown: markdown, theme: theme)) else { return }
            let printInfo = NSPrintInfo.shared
            let operation = webView.printOperation(with: printInfo)
            operation.showsPrintPanel = true
            operation.run()
            _ = webView // keep alive while the (synchronous) panel runs
        }
    }

    // MARK: - Internals

    private static func writePDF(to url: URL, html: String) async {
        guard let webView = await loadOffscreen(html) else { return }
        let data: Data? = await withCheckedContinuation { continuation in
            webView.createPDF(configuration: WKPDFConfiguration()) { result in
                if case .success(let pdf) = result {
                    continuation.resume(returning: pdf)
                } else {
                    continuation.resume(returning: nil)
                }
            }
        }
        guard let data else { return }
        do {
            try data.write(to: url)
        } catch {
            presentError(error)
        }
        _ = webView
    }

    private static func loadOffscreen(_ html: String) async -> WKWebView? {
        // webView + delegate live in this async frame, so they survive the
        // suspension until the page reports didFinish.
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 816, height: 1056))
        let delegate = LoadDelegate()
        webView.navigationDelegate = delegate
        return await withCheckedContinuation { continuation in
            delegate.onDidFinish = { continuation.resume(returning: webView) }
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

private final class LoadDelegate: NSObject, WKNavigationDelegate {
    var onDidFinish: (() -> Void)?

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let callback = onDidFinish
        onDidFinish = nil
        callback?()
    }
}
