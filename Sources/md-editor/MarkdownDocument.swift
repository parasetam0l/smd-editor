import Combine
import Foundation
import UniformTypeIdentifiers

/// Why a file was refused. Opening is the only place that sees bytes it did
/// not write, so this is where "that is not a Markdown document" is decided.
enum MarkdownDocumentError: LocalizedError {
    case notAFile
    case notText
    case tooLarge(Int)

    var errorDescription: String? {
        switch self {
        case .notAFile:
            return "That item is not a file, so it cannot be opened as Markdown."
        case .notText:
            return "That file does not contain text, so it cannot be opened as Markdown."
        case .tooLarge(let limit):
            let size = ByteCountFormatter.string(fromByteCount: Int64(limit),
                                                 countStyle: .file)
            return "That file is larger than \(size), the most this editor will open."
        }
    }
}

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
    /// characters. Only ever updated after a successful write.
    private(set) var fileEncoding: String.Encoding = .utf8
    /// The exact bytes this buffer last read from, or wrote to, its file.
    /// Conflict detection compares these bytes rather than re-decoding the
    /// file with our encoding: a file another editor rewrote in a different
    /// encoding does not decode at all, and a decode failure must never read
    /// as "nothing changed".
    private var savedData: Data?
    /// Whether the file on disk starts with a byte order mark. Decoding drops
    /// it, so without remembering it every save would silently edit the
    /// file's header. Written back ahead of the encoded text.
    private var hasByteOrderMark = false
    /// A buffer pulled back from the recovery store after an interrupted
    /// session. Cleared by the first successful save.
    private(set) var isRecovered = false

    /// The largest document the editor will load. A Markdown file larger than
    /// this is a log dump or a mistake; parsing and highlighting it would
    /// block the app for seconds.
    static let maximumFileSize = 32 * 1024 * 1024

    init(text: String = "", fileURL: URL? = nil, viewMode: ViewMode = .split,
         savedText: String? = nil, isRecovered: Bool = false) {
        self.text = text
        self.fileURL = fileURL
        self.savedText = savedText ?? text
        self.viewMode = viewMode
        self.isRecovered = isRecovered
    }

    var isDirty: Bool { text != savedText }

    var displayName: String {
        let name = fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
        return isRecovered ? "\(name) (Recovered)" : name
    }

    /// Markdown first, plus plain text: people keep notes in `.txt` and in
    /// extensionless files, and refusing them in the open panel while Finder
    /// happily delivers them would be inconsistent.
    static var openContentTypes: [UTType] {
        var types: [UTType] = []
        if let markdown = UTType("net.daringfireball.markdown") { types.append(markdown) }
        types.append(.plainText)
        return types
    }

    /// Saving accepts both, so a `.txt` opened above can be saved back
    /// without the panel insisting on `.md`.
    static var saveContentTypes: [UTType] { openContentTypes }

    static func open(url: URL, viewMode: ViewMode = .split,
                     maximumSize: Int = MarkdownDocument.maximumFileSize) throws -> MarkdownDocument {
        // Resolve first: a symlink is not a regular file itself, but the file
        // it points at is, and that is the file the user opened.
        let target = url.resolvingSymlinksInPath()
        let values = try? target.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        if let isFile = values?.isRegularFile, !isFile {
            throw MarkdownDocumentError.notAFile
        }
        if let size = values?.fileSize, size > maximumSize {
            throw MarkdownDocumentError.tooLarge(maximumSize)
        }
        let data = try Data(contentsOf: target)
        guard data.count <= maximumSize else {
            throw MarkdownDocumentError.tooLarge(maximumSize)
        }
        let decoded = try decode(data)
        let document = MarkdownDocument(text: decoded.text, fileURL: url,
                                        viewMode: viewMode)
        document.fileEncoding = decoded.encoding
        document.savedData = data
        document.hasByteOrderMark = decoded.hasByteOrderMark
        return document
    }

    /// UTF-16 only where the bytes announce themselves with a byte order mark,
    /// then strict UTF-8, then a lossless Latin-1 round-trip so odd bytes
    /// survive a later save unchanged. Anything that is not text at all is
    /// refused here rather than shown as editable garbage: Latin-1 succeeds
    /// for every possible byte, so it cannot be the "is this text?" test —
    /// a NUL byte outside a UTF-16 document is.
    ///
    /// The mark itself is dropped from the string and remembered, so the
    /// buffer never starts with an invisible U+FEFF.
    private static func decode(_ data: Data) throws
        -> (text: String, encoding: String.Encoding, hasByteOrderMark: Bool) {
        let prefix = data.prefix(2)
        if prefix == Data([0xFE, 0xFF]),
           let text = String(data: Data(data.dropFirst(2)), encoding: .utf16BigEndian) {
            return (text, .utf16BigEndian, true)
        }
        if prefix == Data([0xFF, 0xFE]),
           let text = String(data: Data(data.dropFirst(2)), encoding: .utf16LittleEndian) {
            return (text, .utf16LittleEndian, true)
        }
        if data.contains(0) {
            throw MarkdownDocumentError.notText
        }
        if let text = String(data: data, encoding: .utf8) {
            return (text, .utf8, data.starts(with: [0xEF, 0xBB, 0xBF]))
        }
        if let text = String(data: data, encoding: .isoLatin1) {
            return (text, .isoLatin1, false)
        }
        throw MarkdownDocumentError.notText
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

    /// Writes the buffer to `url`, keeping that file's byte order mark, mode
    /// and extended attributes, and writing *through* a symlink: an atomic
    /// write renames a temporary file over the path, which would leave the
    /// link pointing at a regular file and its target holding the old text.
    ///
    /// The rename also replaces the inode, so the mode and xattrs (including
    /// `com.apple.quarantine`) are captured first and restored afterwards. A
    /// save must not silently chmod a private note to 0644.
    private func write(_ string: String, to url: URL,
                       encoding: String.Encoding, hasByteOrderMark: Bool) throws -> Data {
        guard var data = string.data(using: encoding) else {
            // The buffer holds a character this file's encoding cannot
            // represent. Refuse rather than write a file full of '?'.
            throw CocoaError(.fileWriteInapplicableStringEncoding)
        }
        if hasByteOrderMark, let mark = Self.byteOrderMark(for: encoding),
           !data.starts(with: mark) {
            data.insert(contentsOf: mark, at: 0)
        }
        let target = url.resolvingSymlinksInPath()
        let existing = try? FileManager.default.attributesOfItem(atPath: target.path)
        let permissions = existing?[.posixPermissions] as? NSNumber
        let extended = Self.extendedAttributes(atPath: target.path)
        try data.write(to: target, options: .atomic)
        if let permissions {
            try? FileManager.default.setAttributes([.posixPermissions: permissions],
                                                   ofItemAtPath: target.path)
        }
        Self.restoreExtendedAttributes(extended, atPath: target.path)
        return data
    }

    func save() throws {
        guard let fileURL else { throw CocoaError(.fileWriteUnknown) }
        savedData = try write(text, to: fileURL, encoding: fileEncoding,
                              hasByteOrderMark: hasByteOrderMark)
        savedText = text
        isRecovered = false
    }

    func saveAs(_ url: URL) throws {
        // Learn the target's conventions so saving over it keeps them instead
        // of imposing ours — but only commit them once the write happened. A
        // failed write must not leave the buffer pointed at another encoding,
        // or the next plain save would rewrite the *original* file with it.
        var encoding = fileEncoding
        var mark = hasByteOrderMark
        if let existing = try? Data(contentsOf: url),
           let decoded = try? Self.decode(existing) {
            encoding = decoded.encoding
            mark = decoded.hasByteOrderMark
        }
        let written = try write(text, to: url, encoding: encoding,
                                hasByteOrderMark: mark)
        fileEncoding = encoding
        hasByteOrderMark = mark
        fileURL = url
        savedText = text
        savedData = (try? Data(contentsOf: url)) ?? written
        isRecovered = false
    }

    private static func byteOrderMark(for encoding: String.Encoding) -> [UInt8]? {
        if encoding == .utf8 { return [0xEF, 0xBB, 0xBF] }
        if encoding == .utf16BigEndian { return [0xFE, 0xFF] }
        if encoding == .utf16LittleEndian { return [0xFF, 0xFE] }
        return nil
    }

    // MARK: - Extended attributes

    private static func extendedAttributes(atPath path: String) -> [String: Data] {
        let size = listxattr(path, nil, 0, 0)
        guard size > 0 else { return [:] }
        var names = [CChar](repeating: 0, count: size)
        let read = listxattr(path, &names, size, 0)
        guard read > 0 else { return [:] }

        var attributes: [String: Data] = [:]
        var offset = 0
        while offset < read {
            let name = names.withUnsafeBufferPointer { buffer in
                String(cString: buffer.baseAddress!.advanced(by: offset))
            }
            offset += name.utf8.count + 1
            let valueSize = getxattr(path, name, nil, 0, 0, 0)
            guard valueSize > 0 else { continue }
            var value = [UInt8](repeating: 0, count: valueSize)
            let written = value.withUnsafeMutableBytes {
                getxattr(path, name, $0.baseAddress, valueSize, 0, 0)
            }
            if written > 0 { attributes[name] = Data(value[0..<written]) }
        }
        return attributes
    }

    private static func restoreExtendedAttributes(_ attributes: [String: Data],
                                                  atPath path: String) {
        for (name, value) in attributes {
            value.withUnsafeBytes { buffer in
                _ = setxattr(path, name, buffer.baseAddress, buffer.count, 0, 0)
            }
        }
    }
}
