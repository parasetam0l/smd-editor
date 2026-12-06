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
    /// Written once on the main actor, read once in deinit, which is
    /// nonisolated; no other thread touches it.
    nonisolated(unsafe) private var defaultsObserver: NSObjectProtocol?

    init() {
        isEnabled = UserDefaults.standard.object(forKey: "syncEnabled") as? Bool ?? true
        defaultsCancellable = $isEnabled.dropFirst().sink {
            UserDefaults.standard.set($0, forKey: "syncEnabled")
        }
        // The settings window writes the default directly; mirror it here so
        // open documents follow without reopening.
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // The block arrives off the main actor as far as the compiler is
            // concerned, so read and write `isEnabled` on it explicitly.
            Task { @MainActor [weak self] in
                guard let self else { return }
                let saved = UserDefaults.standard.object(forKey: "syncEnabled") as? Bool
                if let saved, saved != self.isEnabled { self.isEnabled = saved }
            }
        }
    }

    deinit {
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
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
        previewEchoUntil = Date().addingTimeInterval(0.4)
        let (line, frac) = topVisibleAnchor(in: tv)
        let fracR = (frac * 1000).rounded() / 1000
        let js = "window.smarkdownScrollToLine && window.smarkdownScrollToLine(\(line), \(fracR));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    /// The top visible line plus how far down that line the visible top sits
    /// (0..1), so the preview glides within a block instead of snapping to
    /// block tops.
    private func topVisibleAnchor(in tv: NSTextView) -> (Int, Double) {
        guard let lm = tv.layoutManager, let tc = tv.textContainer else { return (1, 0) }
        let visibleRect = tv.visibleRect
        let glyphRange = lm.glyphRange(forBoundingRect: visibleRect, in: tc)
        let charRange = lm.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
        let line = lineIndex.lineNumber(forCharOffset: charRange.lowerBound)
        let lineTop = documentY(ofLine: line, in: tv)
        let lineHeight = (tv.font
            ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)).boundingRectForFont.height
        let frac = lineHeight > 0
            ? min(1, max(0, Double((visibleRect.minY - lineTop) / lineHeight)))
            : 0
        return (line, frac)
    }

    /// Document-space Y of a line's first character, finite or zero.
    private func documentY(ofLine line: Int, in tv: NSTextView) -> CGFloat {
        let ns = tv.string as NSString
        let offset = min(lineIndex.charOffset(forLine: line), ns.length)
        guard offset < ns.length, let lm = tv.layoutManager else { return 0 }
        lm.ensureLayout(forCharacterRange: NSRange(location: offset, length: 0))
        let glyph = lm.glyphIndexForCharacter(at: offset)
        var lineRange = NSRange()
        let frag = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &lineRange)
        // Fragments are container-relative; the container sits at the inset.
        let y = frag.minY + tv.textContainerInset.height
        return y.isFinite ? y : 0
    }

    // MARK: - Preview side

    /// Called from the WKWebView script message handler when the user scrolls
    /// the preview: `line`/`nextLine` bound the top visible block, `frac` is
    /// how far through it the reader is.
    func previewScrolled(toLine line: Int, nextLine: Int, frac: Double) {
        guard isEnabled, Date() >= previewEchoUntil, let tv = editorTextView,
              let scrollView = tv.enclosingScrollView else { return }
        editorEchoUntil = Date().addingTimeInterval(0.4)

        // Glide within the block: interpolate between the editor's Y of the
        // block's first line and the next block's first line.
        let y1 = documentY(ofLine: line, in: tv)
        let visibleHeight = scrollView.contentView.bounds.height
        let maxY = max(0, tv.bounds.height - visibleHeight)
        let y2: CGFloat
        if nextLine > lineIndex.lineCount {
            y2 = max(y1, maxY) // last block: run to the end of the document
        } else {
            y2 = documentY(ofLine: nextLine, in: tv)
        }
        let targetY = max(0, y1 + CGFloat(frac) * (y2 - y1) - 4)
        let clampedY = min(targetY, maxY)
        let currentY = scrollView.contentView.bounds.origin.y
        // Deadband: sub-pixel nudges only cause redundant redraws.
        guard abs(clampedY - currentY) >= 1.5 else { return }
        scrollView.contentView.setBoundsOrigin(
            NSPoint(x: scrollView.contentView.bounds.origin.x, y: clampedY)
        )
    }

    /// Temporarily ignore sync in both directions — used while restoring scroll
    /// position after a re-render, so the restore doesn't bounce back to the
    /// editor.
    func suppressEcho(for duration: TimeInterval) {
        let until = Date().addingTimeInterval(duration)
        editorEchoUntil = max(editorEchoUntil, until)
        previewEchoUntil = max(previewEchoUntil, until)
    }


}
