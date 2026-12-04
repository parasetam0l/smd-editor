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
    @AppStorage("theme") private var theme: Theme = .system
    @StateObject private var syncController = ScrollSyncController()

    var body: some View {
        VStack(spacing: 0) {
            content
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(.separator, lineWidth: 1)
                }
                .padding(10)
                .background(Color(nsColor: .windowBackgroundColor))
            Divider()
            statusBar
        }
        .frame(minWidth: 480, minHeight: 320)
        .focusedValue(\.documentActions, documentActions)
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
            ToolbarItemGroup(placement: .primaryAction) {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases) { theme in
                        Label(theme.label, systemImage: theme.systemImage).tag(theme)
                    }
                }
                .pickerStyle(.menu)
                .frame(width: 118)

                Button(action: { syncController.isEnabled.toggle() }) {
                    Label("Scroll sync", systemImage: "arrow.triangle.2.circlepath")
                }
                .help(syncController.isEnabled ? "Scroll sync: on" : "Scroll sync: off")
                .foregroundStyle(syncController.isEnabled ? Color.accentColor : Color.secondary)

                Menu {
                    Button("Export as HTML…") { exportHTML() }
                    Button("Export as PDF…") { exportPDF() }
                    Divider()
                    Button("Print…") { printDoc() }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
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
        MarkdownSourceEditor(text: $document.text, theme: theme, syncController: syncController)
    }

    private var preview: some View {
        MarkdownPreview(markdown: document.text, baseURL: fileURL, theme: theme, syncController: syncController)
    }

    // MARK: - Actions

    private var documentActions: DocumentActions {
        DocumentActions(
            exportHTML: exportHTML,
            exportPDF: exportPDF,
            printDoc: printDoc
        )
    }

    private func exportHTML() {
        Exporter.exportHTML(markdown: document.text, theme: theme, suggestedName: baseName)
    }

    private func exportPDF() {
        Exporter.exportPDF(markdown: document.text, theme: theme, suggestedName: baseName)
    }

    private func printDoc() {
        Exporter.print(markdown: document.text, theme: theme)
    }

    private var baseName: String {
        fileURL?.deletingPathExtension().lastPathComponent ?? "document"
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(countText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(fileLabel)
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(.bar)
    }

    private var fileLabel: String {
        fileURL?.lastPathComponent ?? "Untitled"
    }

    private var countText: String {
        let text = document.text
        let words = text.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).count
        let characters = text.count
        var lines = 1
        for ch in text where ch == "\n" { lines += 1 }
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        let w = formatter.string(from: NSNumber(value: words)) ?? "\(words)"
        let c = formatter.string(from: NSNumber(value: characters)) ?? "\(characters)"
        let l = formatter.string(from: NSNumber(value: lines)) ?? "\(lines)"
        return "\(w) words · \(c) characters · \(l) lines"
    }
}
