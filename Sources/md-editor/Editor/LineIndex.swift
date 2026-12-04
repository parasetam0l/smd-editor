import Foundation

/// Maps between 1-based line numbers and UTF-16 character offsets, with binary
/// search. Used by scroll sync to translate "the top visible editor line" into
/// a character offset (and back) without scanning the document on every scroll.
struct LineIndex {
    /// UTF-16 offset where each line begins. `starts[0] == 0`, one entry per line.
    private(set) var starts: [Int] = [0]
    private(set) var length: Int = 0

    init(_ text: String) {
        rebuild(text)
    }

    mutating func rebuild(_ text: String) {
        let ns = text as NSString
        length = ns.length
        var newStarts: [Int] = [0]
        var i = 0
        while i < length {
            if ns.character(at: i) == 0x0A { // '\n'
                newStarts.append(i + 1)
            }
            i += 1
        }
        starts = newStarts
    }

    var lineCount: Int { starts.count }

    /// 1-based line number containing the given UTF-16 offset.
    func lineNumber(forCharOffset offset: Int) -> Int {
        var lo = 0
        var hi = starts.count - 1
        var result = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= offset {
                result = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return result + 1
    }

    /// UTF-16 offset at the start of the given 1-based line.
    func charOffset(forLine line: Int) -> Int {
        guard line >= 1, line <= starts.count else { return 0 }
        return starts[line - 1]
    }
}
