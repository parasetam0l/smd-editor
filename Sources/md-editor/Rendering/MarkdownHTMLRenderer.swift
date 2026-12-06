import Foundation
import Markdown

/// Renders a swift-markdown tree to an HTML fragment.
///
/// swift-markdown ships its own `HTMLFormatter`, but it flattens headings to
/// plain text (losing inline formatting), emits no heading anchors, and does
/// not escape text or code content. This renderer keeps the same GFM coverage
/// — tables with alignment, task lists, strikethrough — and fixes those gaps.
///
/// Top-level blocks also get a `data-line` attribute (their source line) so the
/// preview can be scroll-synced to the editor. The output is styled by
/// `PreviewPage.stylesheet`.
struct MarkdownHTMLRenderer {
    private var output = ""
    private var headingSlugs: [String: Int] = [:]

    // Per-table rendering state.
    private var columnAlignments: [Table.ColumnAlignment?] = []
    private var tableColumnIndex = 0
    private var inTableHead = false

    /// Set while rendering the single paragraph of a tight list item. GitHub
    /// drops that paragraph's wrapper, so the text stays on the item's own
    /// line — which is what keeps a task item's checkbox beside its label.
    private var inTightItem = false

    static func renderFragment(of document: Document) -> String {
        var renderer = MarkdownHTMLRenderer()
        for child in document.children {
            renderer.render(child, topLevel: true)
        }
        return renderer.output
    }

    // MARK: - Dispatch

    private mutating func render(_ markup: Markup, topLevel: Bool = false) {
        switch markup {
        // MARK: Blocks

        case let heading as Heading:
            output += "<h\(heading.level) id=\"\(uniqueSlug(for: heading.plainText))\"\(dataLine(heading, topLevel))>"
            renderChildren(heading)
            output += "</h\(heading.level)>\n"

        case let codeBlock as CodeBlock:
            let languageAttr: String
            if let language = codeBlock.language, !language.isEmpty {
                languageAttr = " class=\"language-\(escapeAttribute(language))\""
            } else {
                languageAttr = ""
            }
            output += "<pre\(dataLine(codeBlock, topLevel))><code\(languageAttr)>"
            output += escape(codeBlock.code)
            output += "</code></pre>\n"

        case let blockQuote as BlockQuote:
            output += "<blockquote\(dataLine(blockQuote, topLevel))>\n"
            renderChildren(blockQuote)
            output += "</blockquote>\n"

        case is UnorderedList:
            output += "<ul\(dataLine(markup, topLevel))>\n"
            renderChildren(markup)
            output += "</ul>\n"

        case let orderedList as OrderedList:
            let start = orderedList.startIndex == 1 ? "" : " start=\"\(orderedList.startIndex)\""
            output += "<ol\(start)\(dataLine(orderedList, topLevel))>\n"
            renderChildren(orderedList)
            output += "</ol>\n"

        case let listItem as ListItem:
            output += "<li"
            if listItem.checkbox != nil {
                output += " class=\"task-list-item\""
            }
            output += ">"
            if let checkbox = listItem.checkbox {
                output += "<input type=\"checkbox\" disabled=\"\""
                if checkbox == .checked {
                    output += " checked=\"\""
                }
                output += " /> "
            }
            // A single paragraph is what a tight list item parses to. An item
            // with blank lines in it has more children, keeps its paragraphs,
            // and keeps their spacing.
            let isTight = listItem.childCount == 1 && listItem.child(at: 0) is Paragraph
            let wasTight = inTightItem
            inTightItem = isTight
            renderChildren(listItem)
            inTightItem = wasTight
            output += "</li>\n"

        case let table as Table:
            columnAlignments = table.columnAlignments
            output += "<table\(dataLine(table, topLevel))>\n"
            renderChildren(table)
            output += "</table>\n"
            columnAlignments = []

        case is Table.Head:
            output += "<thead>\n<tr>\n"
            inTableHead = true
            tableColumnIndex = 0
            renderChildren(markup)
            inTableHead = false
            output += "</tr>\n</thead>\n"

        case is Table.Body:
            output += "<tbody>\n"
            renderChildren(markup)
            output += "</tbody>\n"

        case is Table.Row:
            output += "<tr>\n"
            tableColumnIndex = 0
            renderChildren(markup)
            output += "</tr>\n"

        case let cell as Table.Cell:
            renderTableCell(cell)

        case let htmlBlock as HTMLBlock:
            // Raw HTML stays supported but answers to the same URL policy as
            // the markup we render ourselves. Applied here, at the one place
            // that knows the text is markup, so escaped code samples — whose
            // href/src are literal text — are never scanned.
            output += Self.neutralizeUnsafeUrls(in: htmlBlock.rawHTML)

        case is ThematicBreak:
            output += "<hr\(dataLine(markup, topLevel)) />\n"

        case let paragraph as Paragraph:
            // Inside a tight list item the paragraph *is* the item's line.
            if inTightItem {
                renderChildren(paragraph)
            } else {
                output += "<p\(dataLine(paragraph, topLevel))>"
                renderChildren(paragraph)
                output += "</p>\n"
            }

        // MARK: Inlines

        case let text as Text:
            output += escape(text.string)

        case let inlineCode as InlineCode:
            output += "<code>\(escape(inlineCode.code))</code>"

        case is Emphasis:
            output += "<em>"
            renderChildren(markup)
            output += "</em>"

        case is Strong:
            output += "<strong>"
            renderChildren(markup)
            output += "</strong>"

        case is Strikethrough:
            output += "<del>"
            renderChildren(markup)
            output += "</del>"

        case let link as Link:
            output += "<a"
            if let destination = link.destination, !destination.isEmpty,
               let href = Self.validatedLinkDestination(destination) {
                output += " href=\"\(escapeAttribute(href))\""
            }
            if let title = link.title, !title.isEmpty {
                output += " title=\"\(escapeAttribute(title))\""
            }
            output += ">"
            renderChildren(link)
            output += "</a>"

        case let image as Image:
            output += "<img"
            if let source = image.source, !source.isEmpty,
               let src = Self.validatedImageSource(source) {
                output += " src=\"\(escapeAttribute(src))\""
            }
            let alt = image.plainText
            if !alt.isEmpty {
                output += " alt=\"\(escapeAttribute(alt))\""
            }
            if let title = image.title, !title.isEmpty {
                output += " title=\"\(escapeAttribute(title))\""
            }
            output += " />"

        case let inlineHTML as InlineHTML:
            output += Self.neutralizeUnsafeUrls(in: inlineHTML.rawHTML)

        case is LineBreak:
            output += "<br />\n"

        case is SoftBreak:
            output += "\n"

        case let symbolLink as SymbolLink:
            if let destination = symbolLink.destination {
                output += "<code>\(escape(destination))</code>"
            }

        case is InlineAttributes:
            break // Transparent for now.

        default:
            // Document, CustomBlock, CustomInline, BlockDirective and Doxygen
            // commands: render children so no content is ever lost.
            renderChildren(markup)
        }
    }

    private mutating func renderChildren(_ markup: Markup) {
        for child in markup.children {
            render(child)
        }
    }

    private mutating func renderTableCell(_ cell: Table.Cell) {
        // Cells with a zero span are placeholders covered by another cell's span.
        guard cell.colspan > 0 && cell.rowspan > 0 else { return }

        let element = inTableHead ? "th" : "td"
        output += "<\(element)"
        if tableColumnIndex < columnAlignments.count,
           let alignment = columnAlignments[tableColumnIndex] {
            output += " class=\"align-\(alignment.cssName)\""
        }
        tableColumnIndex += 1
        if cell.rowspan > 1 {
            output += " rowspan=\"\(cell.rowspan)\""
        }
        if cell.colspan > 1 {
            output += " colspan=\"\(cell.colspan)\""
        }
        output += ">"
        renderChildren(cell)
        output += "</\(element)>\n"
    }

    // MARK: - Helpers

    /// ` data-line="N"` for top-level blocks, so the preview can scroll-sync.
    /// Empty for nested blocks or when source positions are unavailable.
    private func dataLine(_ markup: Markup, _ topLevel: Bool) -> String {
        guard topLevel, let line = markup.range?.lowerBound.line else { return "" }
        return " data-line=\"\(line)\""
    }

    /// GitHub-style heading slug, deduplicated across the document.
    private mutating func uniqueSlug(for text: String) -> String {
        let base = slugify(text)
        guard let count = headingSlugs[base] else {
            headingSlugs[base] = 1
            return base
        }
        headingSlugs[base] = count + 1
        return "\(base)-\(count)"
    }

    private func slugify(_ text: String) -> String {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-_ ")
        let scalars = text.lowercased().unicodeScalars.filter { allowed.contains($0) }
        let slug = String(String.UnicodeScalarView(scalars))
            .replacingOccurrences(of: " ", with: "-")
        return slug.isEmpty ? "section" : slug
    }

    private func escape(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    // MARK: URL policy

    /// Links may leave the preview only through protocols a browser handles
    /// (http, https, mailto) or stay in-page (relative, fragment). Anything
    /// executable or opaque (javascript:, data:, vbscript:, file:) becomes a
    /// dead link rather than a loaded URL.
    static func validatedLinkDestination(_ destination: String) -> String? {
        guard let scheme = urlScheme(of: destination) else { return destination }
        return ["http", "https", "mailto"].contains(scheme) ? destination : nil
    }

    /// Images may load over the network, from the document's own folder, or
    /// as safe inline raster data; scripts and opaque payloads never load.
    static func validatedImageSource(_ source: String) -> String? {
        guard let scheme = urlScheme(of: source) else { return source }
        if ["http", "https", "file"].contains(scheme) { return source }
        if scheme == "data" {
            let lowered = source.lowercased()
            for kind in ["png", "jpeg", "jpg", "gif", "webp", "avif"]
            where lowered.hasPrefix("data:image/\(kind)") {
                return source
            }
        }
        return nil
    }

    /// The scheme of a URL, or nil for a relative reference. A scheme is a
    /// letter-led run of URL-safe characters before the first colon; the
    /// payload after it may hold anything (data URLs are full of slashes),
    /// so the slash test lives in the character set, not in the payload.
    private static func urlScheme(of url: String) -> String? {
        guard let colon = url.firstIndex(of: ":") else { return nil }
        let prefix = url[url.startIndex..<colon]
        guard !prefix.isEmpty,
              let first = prefix.first, first.isLetter,
              prefix.allSatisfy({ character in
                  character.isLetter || character.isNumber
                      || character == "+" || character == "-" || character == "."
              })
        else { return nil }
        return String(prefix).lowercased()
    }

    /// Applied to raw HTML on its way out (see the `HTMLBlock` case): any
    /// href or src attribute whose scheme fails the purpose policy is dropped
    /// with its value, leaving the tag itself intact. Only ever call this on
    /// text known to be markup — over a whole rendered fragment it would also
    /// edit the literal `href="…"` inside a code sample.
    static func neutralizeUnsafeUrls(in html: String) -> String {
        let pattern = #"(href|src)\s*=\s*("([^"]*)"|'([^']*)')"#
        guard let regex = try? NSRegularExpression(pattern: pattern,
                                                   options: [.caseInsensitive])
        else { return html }
        let source = html as NSString
        let matches = regex.matches(in: html,
                                    range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return html }
        let mutable = source.mutableCopy() as! NSMutableString
        for match in matches.reversed() {
            let attrName = match.range(at: 1)
            let quoted = match.range(at: 2)
            guard let valueRange = Range(match.range(at: 3), in: html)
                ?? Range(match.range(at: 4), in: html) else { continue }
            let value = String(html[valueRange])
            let attr = html[Range(attrName, in: html)!].lowercased()
            let ok = attr == "href"
                ? validatedLinkDestination(value) != nil
                : validatedImageSource(value) != nil
            if !ok {
                // Swallow exactly one adjacent space — the leading one when
                // there is one, else the trailing — so <a href="bad">x</a>
                // becomes <a>x</a> without welding neighbouring attributes
                // together.
                var start = attrName.location
                var end = quoted.upperBound
                if start > 0, mutable.character(at: start - 1) == 0x20 {
                    start -= 1
                } else if end < mutable.length, mutable.character(at: end) == 0x20 {
                    end += 1
                }
                mutable.deleteCharacters(in: NSRange(location: start,
                                                     length: end - start))
            }
        }
        return mutable as String
    }

    private func escapeAttribute(_ string: String) -> String {
        escape(string).replacingOccurrences(of: "\"", with: "&quot;")
    }
}

private extension Table.ColumnAlignment {
    var cssName: String {
        switch self {
        case .left: "left"
        case .center: "center"
        case .right: "right"
        }
    }
}
