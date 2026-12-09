import QuickLookUI
import UniformTypeIdentifiers

/// Data-based Quick Look preview for Markdown: render the file to HTML with the
/// shared renderer and hand a data reply back to Quick Look, which displays it
/// natively.
@objc(MDQuickLookProvider)
final class MDQuickLookProvider: QLPreviewProvider, QLPreviewingController {
    /// The most a preview will read. Quick Look asks about any file the user
    /// highlights, so an unbounded read could exhaust the sandboxed extension on
    /// a huge one. Past the cap the preview is truncated rather than refused.
    private static let maximumPreviewBytes = 4 * 1024 * 1024

    func providePreview(
        for request: QLFilePreviewRequest,
        completionHandler: @escaping (QLPreviewReply?, (any Error)?) -> Void
    ) {
        let url = request.fileURL
        do {
            let markdown = try Self.readTextHead(of: url)
            let data = Data(PreviewPage.html(markdown: markdown, theme: .system).utf8)
            // A data reply hands the rendered HTML straight to Quick Look, so it
            // never lands in the temporary directory and previews leave nothing
            // behind.
            let reply = QLPreviewReply(dataOfContentType: .html, contentSize: .zero) { _ in data }
            completionHandler(reply, nil)
        } catch {
            // Surface the failure so Quick Look shows "cannot preview" instead
            // of a blank page standing in for an error.
            completionHandler(nil, error)
        }
    }

    /// Reads at most `maximumPreviewBytes` — whether the file is 1 KB or 1 GB —
    /// decodes it, and notes truncation when it had to cut it short.
    private static func readTextHead(of url: URL) throws -> String {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maximumPreviewBytes) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let text = decode(data)
        if let size, size > maximumPreviewBytes {
            let cap = ByteCountFormatter.string(fromByteCount: Int64(maximumPreviewBytes),
                                                countStyle: .file)
            return text + "\n\n> *Preview truncated at \(cap).*"
        }
        return text
    }

    /// Same order the editor uses: UTF-8, then a lossless Latin-1 round-trip so
    /// a non-UTF-8 file previews rather than going blank. A NUL byte means it
    /// is not text.
    private static func decode(_ data: Data) -> String {
        if data.contains(0) { return "" }
        if let text = String(data: data, encoding: .utf8) { return text }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }
}
