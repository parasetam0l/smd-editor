import SwiftUI

/// How the document pane presents the file, PhpStorm-style.
enum ViewMode: String, CaseIterable, Identifiable {
    case source
    case split
    case preview

    var id: String { rawValue }

    var label: String {
        switch self {
        case .source: "Source"
        case .split: "Split"
        case .preview: "Preview"
        }
    }

    var systemImage: String {
        switch self {
        case .source: "text.alignleft"
        case .split: "rectangle.split.2x1"
        case .preview: "eye"
        }
    }
}

struct DocumentView: View {
    @Binding var document: MarkdownDocument
    /// The file's URL when saved, used to resolve relative images/links.
    var fileURL: URL?

    @AppStorage("viewMode") private var viewMode: ViewMode = .split
    @StateObject private var syncController = ScrollSyncController()

    var body: some View {
        VStack(spacing: 0) {
            content
            Divider()
            statusBar
        }
        .frame(minWidth: 480, minHeight: 320)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Picker("View", selection: $viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Image(systemName: mode.systemImage)
                            .help(mode.label)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
    }

    // MARK: - Panes

    @ViewBuilder
    private var content: some View {
        switch viewMode {
        case .source:
            sourceEditor
        case .preview:
            preview
        case .split:
            HSplitView {
                sourceEditor
                    .frame(minWidth: 240, minHeight: 200)
                preview
                    .frame(minWidth: 240, minHeight: 200)
            }
        }
    }

    private var sourceEditor: some View {
        MarkdownSourceEditor(text: $document.text, theme: .system, syncController: syncController)
    }

    private var preview: some View {
        MarkdownPreview(markdown: document.text, baseURL: fileURL)
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(countText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .background(.bar)
    }

    private var countText: String {
        let text = document.text
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let characters = text.count
        let wf = NumberFormatter()
        wf.numberStyle = .decimal
        let w = wf.string(from: NSNumber(value: words)) ?? "\(words)"
        let c = wf.string(from: NSNumber(value: characters)) ?? "\(characters)"
        return "\(w) words · \(c) characters"
    }
}
