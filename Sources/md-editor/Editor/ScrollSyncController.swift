import AppKit
import Combine
import WebKit

/// Coordinates scroll position between the source editor and the preview.
///
/// Sync is anchor-based: rendered top-level blocks carry a `data-line`
/// attribute (their source line), so we map the editor's top visible line to a
/// preview block and vice versa — not just proportional scrolling.
///
/// Echo prevention uses two independent windows. When we scroll one pane
/// programmatically we only suppress echoes *from the other pane*, so actively
/// scrolling one side is never throttled by its own sync.
@MainActor
final class ScrollSyncController: ObservableObject {
    /// Whether scroll sync is currently active. Toggled from the toolbar and
    /// the settings pane; persisted so the standalone settings window (which
    /// has no document) drives the same setting.
    @Published var isEnabled: Bool = true

    private var defaultsCancellable: AnyCancellable?

    init() {
        isEnabled = UserDefaults.standard.object(forKey: "syncEnabled") as? Bool ?? true
        defaultsCancellable = $isEnabled.dropFirst().sink {
            UserDefaults.standard.set($0, forKey: "syncEnabled")
        }
        // The settings window writes the default directly; mirror it here so
        // open documents follow without reopening.
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let saved = UserDefaults.standard.object(forKey: "syncEnabled") as? Bool
            if let saved, saved != self.isEnabled { self.isEnabled = saved }
        }
    }

    weak var editorTextView: NSTextView?
    weak var webView: WKWebView?

    private(set) var lineIndex = LineIndex("")

    /// Until these dates, ignore sync requests originating from that pane
    /// (they are echoes of a scroll we just caused programmatically).
    private var editorEchoUntil = Date.distantPast
    private var previewEchoUntil = Date.distantPast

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
        guard isEnabled, Date() >= editorEchoUntil, let tv = editorTextView else { return }
        let line = topVisibleLine(in: tv)
        previewEchoUntil = Date().addingTimeInterval(0.4)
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
        guard isEnabled, Date() >= previewEchoUntil else { return }
        editorEchoUntil = Date().addingTimeInterval(0.4)
        scrollToLineInEditor(line)
    }

    /// Temporarily ignore sync in both directions — used while restoring scroll
    /// position after a re-render, so the restore doesn't bounce back to the
    /// editor.
    func suppressEcho(for duration: TimeInterval) {
        let until = Date().addingTimeInterval(duration)
        editorEchoUntil = max(editorEchoUntil, until)
        previewEchoUntil = max(previewEchoUntil, until)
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
