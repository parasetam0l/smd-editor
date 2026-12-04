import SwiftUI

/// How the document pane presents the file. Split view lands in phase 3.
enum ViewMode {
    case source
    case preview
}

struct DocumentView: View {
    @Binding var document: MarkdownDocument
    /// The file's URL when saved, used to resolve relative images/links.
    var fileURL: URL?

    @State private var viewMode: ViewMode = .preview

    var body: some View {
        Group {
            switch viewMode {
            case .source:
                TextEditor(text: $document.text)
                    .font(.system(.body, design: .monospaced))
            case .preview:
                MarkdownPreview(markdown: document.text, baseURL: fileURL)
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .toolbar {
            Picker("View", selection: $viewMode) {
                Text("Source").tag(ViewMode.source)
                Text("Preview").tag(ViewMode.preview)
            }
            .pickerStyle(.segmented)
        }
    }
}
