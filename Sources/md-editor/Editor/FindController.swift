import AppKit
import Combine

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
        isReplaceMode = replace
        isVisible = true
        recompute()
    }

    func hide() {
        isVisible = false
    }

    // MARK: Search

    /// Re-runs the search and selects the first match. Called on every query
    /// or case-sensitivity change and after edits.
    func recompute() {
        guard let tv = textView else {
            matches = []; matchCount = 0; currentMatch = 0
            return
        }
        matches = Self.matchRanges(for: query, caseSensitive: matchCase,
                                   in: tv.string as NSString)
        matchCount = matches.count
        currentMatch = 0
        if !matches.isEmpty { select(matchAt: 0) }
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
        guard !matches.isEmpty else { return }
        select(matchAt: currentMatch % matches.count)
    }

    func previousMatch() {
        guard !matches.isEmpty else { return }
        select(matchAt: (currentMatch + matches.count - 2) % matches.count)
    }

    // MARK: Replace

    func replaceCurrent() {
        guard let tv = textView, matches.indices.contains(currentMatch - 1),
              let storage = tv.textStorage else { return }
        storage.replaceCharacters(in: matches[currentMatch - 1], with: replacement)
        tv.didChangeText()
        recompute()
    }

    func replaceAll() {
        recompute()
        guard let tv = textView, !matches.isEmpty,
              let storage = tv.textStorage else { return }
        // Reverse order so earlier ranges keep their coordinates.
        for range in matches.reversed() {
            storage.replaceCharacters(in: range, with: replacement)
        }
        tv.didChangeText()
        recompute()
    }
}