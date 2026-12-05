import SwiftUI
import UniformTypeIdentifiers

/// A plain-text markdown file. `FileDocument` gives us open/save, autosave,
/// the unsaved-changes guard, tabs and recent files for free.
struct MarkdownDocument: FileDocument {
    var text: String

    init(text: String = "") {
        self.text = text
    }

    static var readableContentTypes: [UTType] {
        // Markdown only. UTType.markdown's availability annotation is
        // unreliable across SDKs, so build it from the registered identifier.
        guard let markdown = UTType("net.daringfireball.markdown") else { return [] }
        return [markdown]
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Lenient decode: replacement characters instead of failing on odd bytes.
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
