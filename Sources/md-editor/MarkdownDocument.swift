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
    /// Published so saving (which only moves savedText) still fires
    /// objectWillChange and the window can drop the dirty dot.
    @Published private(set) var savedText: String
    /// Encoding the file was read with. Save writes back with the same one
    /// so a non-UTF-8 file round-trips instead of turning into replacement
    /// characters.
    private(set) var fileEncoding: String.Encoding = .utf8
    /// The exact bytes this buffer last read from, or wrote to, its file.
    /// Conflict detection compares these bytes rather than re-decoding the
    /// file with our encoding: a file another editor rewrote in a different
    /// encoding does not decode at all, and a decode failure must never read
    /// as "nothing changed".
    private var savedData: Data?
    /// Whether the file opened with a UTF-8 byte order mark. Decoding drops
    /// the mark, so without remembering it every save would silently edit the
    /// file's header. UTF-16 needs no such care: its mark survives as the
    /// text's first character.
    private var hasUTF8ByteOrderMark = false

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
        let (decoded, encoding) = decode(data)
        let document = MarkdownDocument(text: decoded, fileURL: url,
                                        viewMode: viewMode)
        document.fileEncoding = encoding
        document.savedData = data
        document.hasUTF8ByteOrderMark = data.starts(with: [0xEF, 0xBB, 0xBF])
        return document
    }

    /// UTF-8 first (strict: invalid bytes fail rather than becoming
    /// replacement characters), then UTF-16 only where the bytes announce
    /// themselves with a BOM, then a lossless Latin-1 round-trip so odd bytes
    /// survive a later save unchanged.
    ///
    /// UTF-16 cannot be guessed: every even-length run of high bytes decodes
    /// as it, so a short Latin-1 file was read as unrelated text and written
    /// back as something else entirely.
    private static func decode(_ data: Data) -> (String, String.Encoding) {
        let prefix = data.prefix(2)
        if prefix == Data([0xFE, 0xFF]),
           let s = String(data: data, encoding: .utf16BigEndian) {
            return (s, .utf16BigEndian)
        }
        if prefix == Data([0xFF, 0xFE]),
           let s = String(data: data, encoding: .utf16LittleEndian) {
            return (s, .utf16LittleEndian)
        }
        if let s = String(data: data, encoding: .utf8) { return (s, .utf8) }
        if let s = String(data: data, encoding: .isoLatin1) { return (s, .isoLatin1) }
        return (String(decoding: data, as: UTF8.self), .utf8)
    }

    /// True when the file on disk is not the bytes this buffer last read or
    /// wrote: someone else edited it behind us, or it went missing or became
    /// unreadable. Overwriting any of those destroys work, so the save path
    /// asks first — and a file we cannot read counts as changed, never as
    /// untouched.
    func hasExternalChanges() -> Bool {
        guard let fileURL else { return false }
        guard let onDisk = try? Data(contentsOf: fileURL) else { return true }
        guard let savedData else { return true }
        return onDisk != savedData
    }

    /// Writes the buffer to `url`, keeping that file's byte order mark and
    /// writing *through* a symlink: an atomic write renames a temporary file
    /// over the path, which would leave the link pointing at a regular file
    /// and its target holding the old text.
    private func write(_ string: String, to url: URL) throws -> Data {
        guard var data = string.data(using: fileEncoding) else {
            throw CocoaError(.fileWriteUnknown)
        }
        if hasUTF8ByteOrderMark, !data.starts(with: [0xEF, 0xBB, 0xBF]) {
            data.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0)
        }
        try data.write(to: url.resolvingSymlinksInPath(), options: .atomic)
        return data
    }

    func save() throws {
        guard let fileURL else { throw CocoaError(.fileWriteUnknown) }
        savedData = try write(text, to: fileURL)
        savedText = text
    }

    func saveAs(_ url: URL) throws {
        // Learn the target's encoding and byte order mark so saving over it
        // keeps that file's conventions instead of imposing ours.
        if let data = try? Data(contentsOf: url) {
            fileEncoding = Self.decode(data).1
            hasUTF8ByteOrderMark = data.starts(with: [0xEF, 0xBB, 0xBF])
        }
        let written = try write(text, to: url)
        fileURL = url
        savedText = text
        savedData = try? Data(contentsOf: url) ?? written
    }
}
