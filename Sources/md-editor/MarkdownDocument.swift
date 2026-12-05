import Combine
import Foundation
import UniformTypeIdentifiers

/// A markdown buffer owned by the app itself. The app is a normal (not
/// document-based) app, so there is no document system behind this: the model
/// carries the text, the origin URL and the save/save-as, and dirty state is
/// derived (text vs. last saved text) so it cannot drift out of sync.
@MainActor
final class MarkdownDocument: ObservableObject {
    @Published var text: String
    @Published private(set) var fileURL: URL?
    /// Per-window view mode: new documents always start in split, opened
    /// files inherit the last used mode.
    @Published var viewMode: ViewMode = .split
    private var savedText: String

    init(text: String = "", fileURL: URL? = nil, viewMode: ViewMode = .split) {
        self.text = text
        self.fileURL = fileURL
        self.savedText = text
        self.viewMode = viewMode
    }

    var isDirty: Bool { text != savedText }

    var displayName: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    /// Markdown only. UTType.markdown's availability annotation is unreliable
    /// across SDKs, so build it from the registered identifier.
    static var readableContentTypes: [UTType] {
        guard let markdown = UTType("net.daringfireball.markdown") else { return [] }
        return [markdown]
    }

    static func open(url: URL, viewMode: ViewMode = .split) throws -> MarkdownDocument {
        let data = try Data(contentsOf: url)
        // Lenient decode: replacement characters instead of failing on odd bytes.
        return MarkdownDocument(text: String(decoding: data, as: UTF8.self),
                                fileURL: url, viewMode: viewMode)
    }

    func save() throws {
        guard let fileURL else { throw CocoaError(.fileWriteUnknown) }
        try text.write(to: fileURL, atomically: true, encoding: .utf8)
        savedText = text
    }

    func saveAs(_ url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
        fileURL = url
        savedText = text
    }
}
