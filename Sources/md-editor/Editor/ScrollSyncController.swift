import AppKit
import WebKit

/// Coordinates scroll position between the source editor and the preview.
///
/// Sync is anchor-based: rendered top-level blocks carry a `data-line`
/// attribute (their source line), so we map the editor's top visible line to a
/// preview block and vice versa — not just proportional scrolling. A short
/// suppression window after each programmatic scroll prevents echo loops
/// between the two panes.
@MainActor
final class ScrollSyncController: ObservableObject {
    /// Whether scroll sync is currently active. Toggled from the toolbar.
    @Published var isEnabled: Bool = true

    weak var editorTextView: NSTextView?
    weak var webView: WKWebView?

    private(set) var lineIndex = LineIndex("")

    /// Until this date, ignore sync requests coming from the "other" pane
    /// (they are echoes of a scroll we just caused).
    private var suppressUntil = Date.distantPast

    // MARK: - Editor side

    func registerEditor(_ textView: NSTextView) {
        editorTextView = textView
    }

    /// Called by the editor whenever its text changes, to keep the line map fresh.
    func updateText(_ text: String) {
        lineIndex.rebuild(text)
    }

    /// Called (throttled) when the user scrolls the editor.
    func editorScrolled() {
        guard isEnabled, Date() >= suppressUntil, let tv = editorTextView else { return }
        let line = topVisibleLine(in: tv)
        suppressUntil = Date().addingTimeInterval(0.35)
        let js = "window.smdScrollToLine && window.smdScrollToLine(\(line));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func topVisibleLine(in tv: NSTextView) -> Int {
        guard let lm = tv.layoutManager, let tc = tv.textContainer else { return 1 }
        let visibleRect = tv.visibleRect
        let glyphRange = lm.glyphRange(forBoundingRect: visibleRect, in: tc)
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        return lineIndex.lineNumber(forCharOffset: charRange.lowerBound)
    }

    // MARK: - Preview side

    /// Called from the WKWebView script message handler when the user scrolls
    /// the preview.
    func previewScrolled(toLine line: Int) {
        guard isEnabled, Date() >= suppressUntil else { return }
        suppressUntil = Date().addingTimeInterval(0.35)
        scrollToLineInEditor(line)
    }

    private func scrollToLineInEditor(_ line: Int) {
        guard let tv = editorTextView,
              let scrollView = tv.enclosingScrollView else { return }

        let textLength = (tv.string as NSString).length
        let offset = min(lineIndex.charOffset(forLine: line), textLength)
        var actualRange = NSRange(location: 0, length: 0)
        let rect = tv.firstRect(forCharacterRange: NSRange(location: offset, length: 0), actualRange: &actualRange)
        guard rect.minY.isFinite else { return }

        // Align the line near the top of the visible area, clamped to the
        // document so we never scroll into the void.
        let targetY = max(0, rect.minY - 4)
        let docHeight = tv.bounds.height
        let visibleHeight = scrollView.contentView.bounds.height
        let maxY = max(0, docHeight - visibleHeight)
        let clampedY = min(targetY, maxY)
        scrollView.contentView.setBoundsOrigin(
            NSPoint(x: scrollView.contentView.bounds.origin.x, y: clampedY)
        )
    }
}
