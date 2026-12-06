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
    /// The buffer this window edits; owns its URL (nil until saved).
    @ObservedObject var document: MarkdownDocument
    /// Find/replace state, shared with the menu actions.
    @ObservedObject var find: FindController

    @AppStorage("theme") private var theme: Theme = .system
    /// Remote images are a tracking pixel that fires when a received file is
    /// merely opened, so they stay off until the reader asks for them.
    @AppStorage("loadRemoteImages") private var loadRemoteImages = false
    /// Point size for the editor; the preview zooms to match. See `TextSize`.
    @AppStorage(TextSize.defaultsKey) private var textSize: Double = Double(TextSize.standard)
    @StateObject private var syncController = ScrollSyncController()

    var body: some View {
        VStack(spacing: 0) {
            // Find/replace strip: full width between the titlebar and the
            // content card, the Mac convention for find bars.
            if find.isVisible {
                FindBar(controller: find)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            content
                .clipShape(cardShape)
                .overlay {
                    cardShape.strokeBorder(cardBorder, lineWidth: 1)
                }
                .shadow(color: cardShadow, radius: 12, y: 4)
                // No top inset: the card starts under the titlebar instead of
                // floating below it. Sides and bottom keep their margin.
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
            Divider()
            statusBar
        }
        .frame(minWidth: 480, minHeight: 320)
        // The find band slides in and the document gives way smoothly.
        .animation(.smooth(duration: 0.25), value: find.isVisible)
        // Force the whole window (titlebar, toolbar, status bar) to the chosen
        // appearance, not just the panes, so a forced light/dark theme is coherent.
        .onAppear {
            NSApp.appearance = theme.appearance
            find.model = document
            find.viewMode = document.viewMode
        }
        .onChange(of: theme) { _, newValue in NSApp.appearance = newValue.appearance }
        // Remember the mode for documents opened later; new documents still
        // start in split regardless.
        .onChange(of: document.viewMode) { _, newValue in
            UserDefaults.standard.set(newValue.rawValue, forKey: "viewMode")
            // The find bar follows the mode: preview is find-only, and its
            // matches live in the page rather than the editor.
            find.viewMode = newValue
            if find.isVisible { find.recompute() }
        }
        // Editor edits invalidate every match range: recompute so marks,
        // counts and replace never act on stale ranges. Without stealing
        // the selection, or typing with the bar open would yank the caret
        // to the first match on every keystroke.
        .onChange(of: document.text) { _, _ in
            if find.isVisible { find.recompute(selectFirst: false) }
        }

        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // On macOS 26 the system renders this as a native liquid-glass
                // segmented control with every segment visible.
                Picker("View", selection: $document.viewMode) {
                    ForEach(ViewMode.allCases) { mode in
                        Image(systemName: mode.systemImage)
                            .accessibilityLabel(Text(mode.label))
                            .help(mode.label)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel("View mode")
            }
        }
    }

    /// One continuous 12 pt radius on all four corners; the card sits directly
    /// under the titlebar, so the top corners are the ones the bar meets.
    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
    }

    // MARK: - Panes

    @ViewBuilder
    private var content: some View {
        switch document.viewMode {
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
        MarkdownSourceEditor(text: $document.text, theme: theme,
                             fontSize: CGFloat(textSize),
                             syncController: syncController, findController: find)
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
                .foregroundStyle(.secondary)
            Text("Start writing Markdown")
                .foregroundStyle(.secondary)
            Text("⌘N new · ⌘O open")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .allowsHitTesting(false)
    }

    private var preview: some View {
        MarkdownPreview(markdown: document.text, baseURL: document.fileURL,
                        theme: theme, allowsRemoteImages: loadRemoteImages,
                        textSize: CGFloat(textSize),
                        syncController: syncController, findController: find)
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            Text(countText)
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer()
            // The window title already names the file, so the corner is worth
            // more as a text-size control than as a second copy of it.
            TextSizeStepper(size: $textSize)
                .fixedSize()
        }
        // No opaque band: the frosted window shows through, separated by a
        // hairline, so the bar reads as part of the glass.
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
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

    @MainActor private var cardBorder: Color {
        theme.isDark
            ? Color(.sRGB, red: 0.22, green: 0.22, blue: 0.27, opacity: 1)
            : Color(.sRGB, red: 0.80, green: 0.80, blue: 0.84, opacity: 1)
    }

    @MainActor private var cardShadow: Color {
        theme.isDark ? .black.opacity(0.45) : .black.opacity(0.12)
    }

}

/// Settings pane: appearance and scroll sync, on a single leading guide.
struct SettingsView: View {
    @Binding var theme: Theme
    @Binding var syncEnabled: Bool
    @Binding var loadRemoteImages: Bool
    /// Same key as the status-bar control, so either one moves the other.
    @AppStorage(TextSize.defaultsKey) private var textSize: Double = Double(TextSize.standard)
    /// Closes the host (sheet or window); falls back to the SwiftUI dismiss.
    var onDismiss: (() -> Void)? = nil
    @State private var isMarkdownDefault = DefaultMarkdownApp.isDefault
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

                HStack(spacing: 10) {
                    Text("Text size")
                    Spacer()
                    Text("\(Int(textSize)) pt")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    TextSizeStepper(size: $textSize, style: .control)
                }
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

            settingsGroup("Privacy") {
                HStack {
                    Text("Load remote images in the preview")
                    Spacer()
                    Toggle("", isOn: $loadRemoteImages)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
                Text("Off keeps a document from contacting a server just by being opened.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            settingsGroup("Default app") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Open .md files in sMarkdown Editor")
                        Text(isMarkdownDefault
                             ? "sMarkdown Editor is the default for Markdown."
                             : "Let macOS make sMarkdown Editor the default for .md files.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if isMarkdownDefault {
                        Label("Default", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Button("Make default") {
                            Task {
                                await DefaultMarkdownApp.makeDefault()
                                isMarkdownDefault = DefaultMarkdownApp.isDefault
                            }
                        }
                    }
                }
            }

            HStack {
                Spacer()
                Button("Done") {
                    if let onDismiss { onDismiss() } else { dismiss() }
                }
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
