import AppKit
import Combine
import WebKit

/// Per-window find/replace state, operated on the focused source editor.
///
/// The system NSTextFinder never showed its bar inside our embedded editor
/// (no bar container in the SwiftUI-hosted window), so the bar is ours: a
/// SwiftUI overlay on the editor pane (see `FindBar`). Menu items and the
/// ⌘ shortcuts route here through `DocumentWindowManager.focused`.
///
/// Edits go through `textStorage` + `didChangeText()`, which routes back via
/// the text view delegate — so replace stays undoable and the model, word
/// count and highlighting all refresh through the normal edit path.
@MainActor
final class FindController: ObservableObject {
    weak var textView: NSTextView?
    /// Preview-mode counterpart: matches are highlighted in the page.
    weak var webView: WKWebView?
    /// Text source for preview mode (the editor view isn't in the hierarchy).
    weak var model: MarkdownDocument?
    /// Drives which find flavor is live; kept in sync by DocumentView.
    var viewMode: ViewMode = .split
    /// Replace is a source/split affordance; preview mode is find-only.
    var allowsReplace: Bool { viewMode != .preview }

    @Published var isVisible = false
    @Published var isReplaceMode = false
    @Published var query = ""
    @Published var replacement = ""
    @Published var matchCase = false

    @Published private(set) var matchCount = 0
    /// 1-based index of the selected match; 0 means "no match".
    @Published private(set) var currentMatch = 0

    private var matches: [NSRange] = []

    // MARK: Bar visibility

    func show(replace: Bool) {
        isReplaceMode = replace && allowsReplace
        isVisible = true
        recompute()
    }

    func hide() {
        isVisible = false
        if viewMode == .preview {
            webView?.evaluateJavaScript("window.smarkdownClear && window.smarkdownClear()",
                                        completionHandler: nil)
        } else {
            (textView?.delegate as? MarkdownSourceEditor.Coordinator)?
                .setFindRanges([])
        }
    }

    // MARK: Search

    /// Re-runs the search and selects the first match. Called on every query
    /// or case-sensitivity change and after edits; edit-triggered passes
    /// pass selectFirst: false so typing never moves the caret.
    func recompute(selectFirst: Bool = true) {
        if viewMode == .preview {
            recomputeInPreview()
            return
        }
        guard let tv = textView else {
            matches = []; matchCount = 0; currentMatch = 0
            return
        }
        matches = Self.matchRanges(for: query, caseSensitive: matchCase,
                                   in: tv.string as NSString)
        matchCount = matches.count
        currentMatch = 0
        // Source mode gets real marks, washed in the accent, instead of
        // relying on the selection moving.
        (textView?.delegate as? MarkdownSourceEditor.Coordinator)?
            .setFindRanges(matches)
        guard selectFirst else { return }
        if !matches.isEmpty {
            select(matchAt: 0)
        } else {
            // No matches: drop the previous match's selection, otherwise its
            // highlight lingers as stale "last found" data.
            let caret = tv.selectedRange().location
            tv.setSelectedRange(NSRange(location: caret, length: 0))
        }
    }

    /// Preview mode: count against the model text, highlight in the page.
    private func recomputeInPreview() {
        guard let model else {
            matches = []; matchCount = 0; currentMatch = 0
            return
        }
        matches = Self.matchRanges(for: query, caseSensitive: matchCase,
                                   in: model.text as NSString)
        matchCount = matches.count
        currentMatch = matchCount == 0 ? 0 : 1
        let js = "window.smarkdownSetQuery && window.smarkdownSetQuery(\(Self.jsString(query)), \(matchCase));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private static func jsString(_ s: String) -> String {
        let escaped = s.replacingOccurrences(of: "\\", with: "\\\\")
                       .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    static func matchRanges(for query: String, caseSensitive: Bool,
                            in text: NSString) -> [NSRange] {
        guard !query.isEmpty, text.length > 0 else { return [] }
        var options: NSString.CompareOptions = []
        if !caseSensitive { options.insert(.caseInsensitive) }
        var search = NSRange(location: 0, length: text.length)
        var out: [NSRange] = []
        while search.length > 0 {
            let found = text.range(of: query, options: options, range: search, locale: nil)
            guard found.location != NSNotFound else { break }
            out.append(found)
            let nextLocation = found.location + found.length
            guard nextLocation < text.length else { break }
            search = NSRange(location: nextLocation,
                             length: text.length - nextLocation)
        }
        return out
    }

    private func select(matchAt index: Int) {
        guard let tv = textView, matches.indices.contains(index) else { return }
        currentMatch = index + 1
        tv.setSelectedRange(matches[index])
        tv.scrollRangeToVisible(matches[index])
    }

    func nextMatch() {
        if viewMode == .preview {
            stepPreview(forward: true)
            return
        }
        guard !matches.isEmpty else { return }
        select(matchAt: currentMatch % matches.count)
    }

    func previousMatch() {
        if viewMode == .preview {
            stepPreview(forward: false)
            return
        }
        guard !matches.isEmpty else { return }
        select(matchAt: (currentMatch + matches.count - 2) % matches.count)
    }

    private func stepPreview(forward: Bool) {
        guard matchCount > 0 else { return }
        if forward {
            currentMatch = currentMatch >= matchCount ? 1 : currentMatch + 1
        } else {
            currentMatch = currentMatch <= 1 ? matchCount : currentMatch - 1
        }
        webView?.evaluateJavaScript(
            "window.smarkdownStep && window.smarkdownStep(\(forward ? 1 : -1))",
            completionHandler: nil)
    }

    // MARK: Replace

    /// Replace goes through `insertText` on a selected range: that is the
    /// text view's own editing path, so the edit is undoable and the model
    /// stays in sync via the delegate (raw textStorage edits were neither).
    func replaceCurrent() {
        guard let tv = textView, matches.indices.contains(currentMatch - 1) else { return }
        let replaced = matches[currentMatch - 1]
        // The input-client form is the one AppKit still supports; the plain
        // insertText(_:) was deprecated in 10.11 and is documented as not for
        // application use. This still routes through the delegate, so the
        // replacement is undoable and the model follows.
        tv.insertText(replacement, replacementRange: replaced)
        recompute()
        // Move on to the next occurrence: recompute lands on the first
        // match, but the one we just replaced sits behind us. Pick the
        // first new match at or after the replacement's end, wrap to the
        // top when the document has none left, and settle on the replaced
        // spot itself when the replacement still matches the query.
        let from = replaced.location + (replacement as NSString).length
        if let next = matches.firstIndex(where: { $0.location >= from })
            ?? matches.firstIndex(where: { $0.location >= replaced.location }) {
            select(matchAt: next)
        } else if !matches.isEmpty {
            select(matchAt: 0)
        }
    }

    func replaceAll() {
        recompute()
        guard let tv = textView, !matches.isEmpty else { return }
        // One undo step for the whole operation: apply every range to a
        // copy of the document and swap it in with a single edit, instead of
        // one insertText (and one undo action) per match. Reverse order so
        // earlier ranges keep their coordinates in the copy.
        let source = tv.string as NSString
        var replaced = source as String
        for range in matches.reversed() {
            guard let r = Range(range, in: replaced) else { continue }
            replaced.replaceSubrange(r, with: replacement)
        }
        tv.insertText(replaced, replacementRange: NSRange(location: 0, length: source.length))
        recompute()
    }
}