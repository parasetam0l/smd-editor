import SwiftUI
import AppKit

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
    @State private var showSettings = false

    var body: some View {
        VStack(spacing: 0) {
            content
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: 1)
                }
                .shadow(color: cardShadow, radius: 12, y: 4)
                .padding(12)
                .background(backdropColor)
            Divider()
            statusBar
        }
        .frame(minWidth: 480, minHeight: 320)
        // Force the whole window (titlebar, toolbar, status bar) to the chosen
        // appearance, not just the panes, so a forced light/dark theme is coherent.
        .onAppear { NSApp.appearance = theme.appearance }
        .onChange(of: theme) { _, newValue in NSApp.appearance = newValue.appearance }
        .focusedValue(\.documentActions, documentActions)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                ViewModeSwitcher(selection: $viewMode)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(theme: $theme, syncEnabled: syncEnabledBinding)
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
            .overlay {
                if document.text.isEmpty {
                    emptyEditorState
                }
            }
    }

    /// Shown over an empty editor so a brand-new document isn't a blank pane.
    private var emptyEditorState: some View {
        VStack(spacing: 6) {
            Image(systemName: "text.alignleft")
                .font(.title)
                .foregroundStyle(.tertiary)
            Text("Start writing Markdown")
                .foregroundStyle(.secondary)
            Text("⌘N new · ⌘O open")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .allowsHitTesting(false)
    }

    private var preview: some View {
        MarkdownPreview(markdown: document.text, baseURL: fileURL, theme: theme, syncController: syncController)
    }

    // MARK: - Actions

    private var documentActions: DocumentActions {
        DocumentActions(
            exportHTML: exportHTML,
            exportPDF: exportPDF,
            printDoc: printDoc,
            openSettings: { showSettings = true }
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
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Button(action: { showSettings = true }) {
                Image(systemName: "gearshape")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Settings")
            .foregroundStyle(.secondary)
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
        // Plain integers: locale grouping renders 1122 as "1.122" in some
        // locales, which reads like a decimal in a count.
        return "\(words) words · \(characters) characters · \(lines) lines"
    }

    // MARK: - Chrome colors

    @MainActor private var backdropColor: Color {
        theme.isDark
            ? Color(.sRGB, red: 0.055, green: 0.055, blue: 0.070, opacity: 1)
            : Color(.sRGB, red: 0.90, green: 0.90, blue: 0.92, opacity: 1)
    }

    @MainActor private var cardBorder: Color {
        theme.isDark
            ? Color(.sRGB, red: 0.22, green: 0.22, blue: 0.27, opacity: 1)
            : Color(.sRGB, red: 0.80, green: 0.80, blue: 0.84, opacity: 1)
    }

    @MainActor private var cardShadow: Color {
        theme.isDark ? .black.opacity(0.45) : .black.opacity(0.12)
    }

    private var syncEnabledBinding: Binding<Bool> {
        Binding(get: { syncController.isEnabled }, set: { syncController.isEnabled = $0 })
    }
}

/// A clear three-segment view-mode control. The toolbar's built-in segmented
/// picker renders its unselected segments almost invisibly, so this draws the
/// track, the selected pill, and the glyphs itself.
struct ViewModeSwitcher: View {
    @Binding var selection: ViewMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(ViewMode.allCases) { mode in
                Button {
                    selection = mode
                } label: {
                    Image(systemName: mode.systemImage)
                        .frame(width: 36, height: 22)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(selection == mode ? Color.primary : Color.secondary)
                .background {
                    if selection == mode {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.accentColor.opacity(0.18))
                    }
                }
                .help(mode.label)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color(nsColor: .quaternarySystemFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.5)
        )
    }
}

/// Settings pane: appearance and scroll sync, on a single leading guide.
struct SettingsView: View {
    @Binding var theme: Theme
    @Binding var syncEnabled: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image(systemName: "gearshape")
                    .foregroundStyle(.secondary)
                Text("Settings")
                    .font(.headline)
                Spacer()
            }

            settingsGroup("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases) { option in
                        Label(option.label, systemImage: option.systemImage).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Text("Auto follows the system appearance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsGroup("Editing") {
                HStack {
                    Text("Keep editor and preview scroll positions in sync")
                    Spacer()
                    Toggle("", isOn: $syncEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A labelled rounded group; header and controls share one leading guide.
    @ViewBuilder
    private func settingsGroup<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.semibold))
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .quaternarySystemFill))
        )
    }
}
