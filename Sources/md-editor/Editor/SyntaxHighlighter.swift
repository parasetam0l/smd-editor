import AppKit

/// Regex-driven Markdown syntax highlighting for an `NSTextStorage`.
///
/// Highlighting is applied in place (attributes only, text untouched) so it
/// never interferes with the editor's undo stack or caret. It is fence-aware:
/// content inside ``` / ~~~ blocks is styled as code and skipped by the
/// inline/block rules. Underscore emphasis uses word-boundary lookarounds so
/// `snake_case` words are not falsely italicized.
enum SyntaxHighlighter {
    struct Fonts {
        let base: NSFont
        let bold: NSFont
        let italic: NSFont
        let boldItalic: NSFont

        init(base: NSFont) {
            self.base = base
            let manager = NSFontManager.shared
            let boldFont = manager.convert(base, toHaveTrait: .boldFontMask)
            self.bold = boldFont
            self.italic = manager.convert(base, toHaveTrait: .italicFontMask)
            self.boldItalic = manager.convert(boldFont, toHaveTrait: .italicFontMask)
        }
    }

    // One combined inline pass. Alternation order matters: more specific
    // tokens come first so they win over their substrings.
    private static let inlineRegex = try! NSRegularExpression(pattern:
        #"(?<code>`+[^`\n]+`+)"#
        + #"|(?<bolditalic>\*\*\*[^\s*][^*\n]*\*\*\*|(?<!\w)___[^\s_][^_\n]*___(?!\w))"#
        + #"|(?<bold>\*\*[^\s*][^*\n]*\*\*|(?<!\w)__[^\s_][^_\n]*__(?!\w))"#
        + #"|(?<italic>\*[^\s*][^*\n]*\*|(?<!\w)_[^\s_][^_\n]*_(?!\w))"#
        + #"|(?<strike>~~[^~\n]+~~)"#
        + #"|(?<image>!\[[^\]\n]*\]\([^)\n]*\))"#
        + #"|(?<link>\[[^\]\n]*\]\([^)\n]*\))"#
        + #"|(?<html></?[A-Za-z][A-Za-z0-9-]*(?:\s[^>\n]*)?/?>)"#)

    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,6})[ \t]+[^\n]*"#, options: [.anchorsMatchLines])
    private static let quoteRegex = try! NSRegularExpression(pattern: #"^[ \t]*>[^\n]*"#, options: [.anchorsMatchLines])
    private static let listMarkerRegex = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+][ \t]+|\d+[.)][ \t]+)"#, options: [.anchorsMatchLines])
    private static let ruleRegex = try! NSRegularExpression(pattern: #"^[ \t]*(?:[-*_] ){2,}[-*_][ \t]*$"#, options: [.anchorsMatchLines])

    /// Re-apply highlighting to the whole storage. Called (debounced) after edits.
    static func highlight(_ textStorage: NSTextStorage, font: NSFont, palette: EditorPalette) {
        let fonts = Fonts(base: font)
        let nsString = textStorage.string as NSString
        let fullRange = NSRange(location: 0, length: nsString.length)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15

        textStorage.beginEditing()

        // 1. Reset to base attributes everywhere. `setAttributes` (not
        //    `addAttributes`) clears stale underlines/backgrounds/colors left
        //    by a previous pass, so re-highlighting is idempotent.
        textStorage.setAttributes([
            .font: fonts.base,
            .foregroundColor: palette.text,
            .paragraphStyle: paragraph,
        ], range: fullRange)

        // 2. Fenced code blocks get a background and code color; their ranges
        //    are excluded from the rules below.
        let codeRanges = fencedCodeRanges(in: nsString)
        for range in codeRanges {
            textStorage.addAttributes([
                .backgroundColor: palette.codeBackground,
                .foregroundColor: palette.codeText,
            ], range: range)
        }

        let context = HighlightContext(nsString: nsString, codeRanges: codeRanges)

        // 3. Block-level styling (headings, quotes, list markers, rules).
        applyBlockStyles(textStorage, context: context, fonts: fonts, palette: palette)

        // 4. Inline styling (emphasis, code, links, images, HTML).
        applyInlineStyles(textStorage, context: context, fonts: fonts, palette: palette)

        textStorage.endEditing()
    }

    // MARK: - Fenced code detection

    private static func fencedCodeRanges(in ns: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var inCode = false
        var codeStart = 0
        var index = 0

        while index < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: index, length: 0))
            let line = ns.substring(with: lineRange).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                if inCode {
                    inCode = false
                    ranges.append(NSRange(location: codeStart, length: lineRange.upperBound - codeStart))
                } else {
                    inCode = true
                    codeStart = lineRange.location
                }
            }
            index = lineRange.upperBound
        }
        if inCode { // Unterminated fence: style to the end of the document.
            ranges.append(NSRange(location: codeStart, length: ns.length - codeStart))
        }
        return ranges
    }

    // MARK: - Styles

    private struct HighlightContext {
        let nsString: NSString
        let codeRanges: [NSRange]

        func isInsideCode(_ range: NSRange) -> Bool {
            codeRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }
    }

    private static func applyBlockStyles(_ textStorage: NSTextStorage,
                                         context: HighlightContext,
                                         fonts: Fonts,
                                         palette: EditorPalette) {
        let source = context.nsString as String
        let fullRange = NSRange(location: 0, length: context.nsString.length)

        for match in headingRegex.matches(in: source, range: fullRange) where !context.isInsideCode(match.range) {
            textStorage.addAttributes([
                .foregroundColor: palette.heading,
                .font: fonts.bold,
            ], range: match.range)
        }

        for match in quoteRegex.matches(in: source, range: fullRange) where !context.isInsideCode(match.range) {
            textStorage.addAttributes([.foregroundColor: palette.quote], range: match.range)
        }

        for match in ruleRegex.matches(in: source, range: fullRange) where !context.isInsideCode(match.range) {
            textStorage.addAttributes([.foregroundColor: palette.markup], range: match.range)
        }

        for match in listMarkerRegex.matches(in: source, range: fullRange) where !context.isInsideCode(match.range) {
            guard let markerRange = Range(match.range(at: 2), in: source) else { continue }
            let nsRange = NSRange(markerRange, in: source)
            if !context.isInsideCode(nsRange) {
                textStorage.addAttributes([.foregroundColor: palette.listMarker], range: nsRange)
            }
        }
    }

    private static func applyInlineStyles(_ textStorage: NSTextStorage,
                                          context: HighlightContext,
                                          fonts: Fonts,
                                          palette: EditorPalette) {
        let source = context.nsString as String
        let fullRange = NSRange(location: 0, length: context.nsString.length)

        for match in inlineRegex.matches(in: source, range: fullRange) where !context.isInsideCode(match.range) {
            let range = match.range

            if match.range(withName: "code").location != NSNotFound {
                textStorage.addAttributes([
                    .foregroundColor: palette.codeText,
                    .backgroundColor: palette.codeBackground,
                ], range: range)
            } else if match.range(withName: "bolditalic").location != NSNotFound {
                textStorage.addAttributes([.font: fonts.boldItalic], range: range)
            } else if match.range(withName: "bold").location != NSNotFound {
                textStorage.addAttributes([.font: fonts.bold], range: range)
            } else if match.range(withName: "italic").location != NSNotFound {
                textStorage.addAttributes([.font: fonts.italic], range: range)
            } else if match.range(withName: "strike").location != NSNotFound {
                textStorage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue], range: range)
            } else if match.range(withName: "image").location != NSNotFound
                        || match.range(withName: "link").location != NSNotFound {
                textStorage.addAttributes([
                    .foregroundColor: palette.link,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: range)
            } else if match.range(withName: "html").location != NSNotFound {
                textStorage.addAttributes([.foregroundColor: palette.markup], range: range)
            }
        }
    }
}
