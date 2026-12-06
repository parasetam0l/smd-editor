import SwiftUI
import AppKit

/// NSTextView-backed Markdown source editor with live syntax highlighting.
///
/// Highlighting is debounced and applied in place (attributes only), so typing
/// and undo stay native. The view reports its top visible line to the
/// `ScrollSyncController` and can be scrolled to a line by it.
struct MarkdownSourceEditor: NSViewRepresentable {
    @Binding var text: String
    var theme: Theme
    /// Point size of the source font; see `TextSize`.
    var fontSize: CGFloat = TextSize.standard
    var syncController: ScrollSyncController
    var findController: FindController?

    static func editorFont(_ size: CGFloat) -> NSFont {
        .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, syncController: syncController)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        let textView = MarkdownTextView()

        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFontPanel = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = Self.editorFont(fontSize)
        textView.textContainerInset = NSSize(width: 12, height: 10)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.delegate = context.coordinator
        textView.string = text
        textView.onEffectiveAppearanceChange = { [weak coordinator = context.coordinator] in
            coordinator?.applyTheme()
        }

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        // The thinnest the system offers: overlay scrollers, which fade
        // when idle instead of sitting as a wide permanent bar.
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true

        // Watch scrolling so we can drive preview sync.
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.contentViewBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        context.coordinator.textView = textView
        context.coordinator.scrollView = scrollView
        context.coordinator.theme = theme
        context.coordinator.fontSize = fontSize
        context.coordinator.applyTheme()
        context.coordinator.scheduleHighlight(immediate: true)
        syncController.registerEditor(textView)
        syncController.updateText(text)
        findController?.textView = textView

        return scrollView
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        // The scroll view holds the observer registration; nothing else does.
        NotificationCenter.default.removeObserver(coordinator)
        coordinator.textView = nil
        coordinator.scrollView = nil
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.syncController = syncController
        if let textView = context.coordinator.textView {
            syncController.registerEditor(textView)
            findController?.textView = textView
        }

        // Push text changes that came from outside the text view (undo via the
        // Edit menu, programmatic edits). Typing flows the other way and is
        // caught by the `tv.string != text` guard.
        if let tv = context.coordinator.textView, tv.string != text {
            tv.string = text
            context.coordinator.scheduleHighlight(immediate: true)
            syncController.updateText(text)
        }
        context.coordinator.theme = theme
        context.coordinator.applyTheme()
        if context.coordinator.fontSize != fontSize {
            context.coordinator.fontSize = fontSize
            context.coordinator.applyFontSize()
        }
    }

    // MARK: - Coordinator

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        private var text: Binding<String>
        var syncController: ScrollSyncController
        var theme: Theme = .system
        var fontSize: CGFloat = TextSize.standard

        weak var textView: MarkdownTextView?
        weak var scrollView: NSScrollView?

        private var highlightTask: Task<Void, Never>?
        private var lastIsDark: Bool?
        private var lastScrollSync = Date.distantPast

        init(text: Binding<String>, syncController: ScrollSyncController) {
            self.text = text
            self.syncController = syncController
        }

        // MARK: NSTextViewDelegate

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            let newText = tv.string
            text.wrappedValue = newText
            syncController.updateText(newText)
            scheduleHighlight()
        }

        // MARK: Highlighting

        func scheduleHighlight(immediate: Bool = false) {
            highlightTask?.cancel()
            let delay: UInt64 = immediate ? 0 : 100_000_000 // 100ms debounce
            highlightTask = Task { @MainActor [weak self] in
                if delay > 0 {
                    try? await Task.sleep(nanoseconds: delay)
                    if Task.isCancelled { return }
                }
                self?.runHighlight()
            }
        }

        private func runHighlight() {
            guard let tv = textView, let ts = tv.textStorage else { return }
            let font = tv.font ?? MarkdownSourceEditor.editorFont(fontSize)
            let palette = EditorPalette.current(theme)
            SyntaxHighlighter.highlight(ts, font: font, palette: palette)
            tv.typingAttributes = [
                .font: font,
                .foregroundColor: palette.text,
            ]
            // The highlighter rebuilds attributes wholesale, so find marks
            // are re-applied on top of every pass instead of surviving it.
            applyFindMarks(ts)
        }

        // MARK: Find marks

        /// Match ranges from the find bar, washed in the system accent.
        /// Re-applied after each highlight pass; cleared via empty ranges.
        private var findRanges: [NSRange] = []

        func setFindRanges(_ ranges: [NSRange]) {
            guard let ts = textView?.textStorage else { return }
            for range in findRanges where NSMaxRange(range) <= ts.length {
                ts.removeAttribute(.backgroundColor, range: range)
            }
            findRanges = ranges
            applyFindMarks(ts)
            // The cleanup above can clip a code-block background the old
            // ranges overlapped; a highlight pass restores it and keeps the
            // marks on top of future passes.
            scheduleHighlight()
        }

        private func applyFindMarks(_ ts: NSTextStorage) {
            let accent = NSColor.controlAccentColor.withAlphaComponent(0.30)
            for range in findRanges where NSMaxRange(range) <= ts.length {
                ts.addAttribute(.backgroundColor, value: accent, range: range)
            }
        }

        // MARK: Theme

        /// Applies colors/appearance for the current theme. Re-highlights only
        /// when light/dark actually flips, so it is cheap to call on every view
        /// update.
        func applyTheme() {
            guard let tv = textView, let scrollView = scrollView else { return }
            let palette = EditorPalette.current(theme)

            tv.backgroundColor = palette.background
            tv.insertionPointColor = palette.text
            tv.selectedTextAttributes = [.backgroundColor: palette.selection]
            scrollView.backgroundColor = palette.background
            tv.appearance = theme.appearance
            scrollView.appearance = theme.appearance

            let isDark = theme.isDark
            if isDark != lastIsDark {
                lastIsDark = isDark
                scheduleHighlight()
            }
        }

        /// A new point size re-stamps the font over every highlighted range;
        /// the highlighter derives headings and code from the base font, so one
        /// pass is enough.
        func applyFontSize() {
            guard let tv = textView else { return }
            tv.font = MarkdownSourceEditor.editorFont(fontSize)
            scheduleHighlight(immediate: true)
        }

        // MARK: Scroll sync

        @objc func contentViewBoundsDidChange(_ notification: Notification) {
            let now = Date()
            // Fast enough to glide, slow enough to skip redundant JS round trips.
            guard now.timeIntervalSince(lastScrollSync) > 0.03 else { return }
            lastScrollSync = now
            syncController.editorScrolled()
        }
    }
}

/// NSTextView that reports effective-appearance changes so the editor can
/// re-theme live when the system switches between light and dark.
final class MarkdownTextView: NSTextView {
    var onEffectiveAppearanceChange: (() -> Void)?

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onEffectiveAppearanceChange?()
    }
}
