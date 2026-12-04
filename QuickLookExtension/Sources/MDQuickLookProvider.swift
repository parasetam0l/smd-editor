import QuickLookUI

/// Data-based Quick Look preview for Markdown: render the file to HTML with the
/// shared renderer and hand the reply to Quick Look, which displays it natively.
@objc(MDQuickLookProvider)
final class MDQuickLookProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(
        for request: QLFilePreviewRequest,
        completionHandler: @escaping (QLPreviewReply?, (any Error)?) -> Void
    ) {
        let url = request.fileURL
        let markdown = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let html = PreviewPage.html(markdown: markdown, theme: .system)

        do {
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("md-quicklook-\(UUID().uuidString).html")
            try html.write(to: tmp, atomically: true, encoding: .utf8)
            completionHandler(QLPreviewReply(fileURL: tmp), nil)
        } catch {
            completionHandler(nil, error)
        }
    }
}
