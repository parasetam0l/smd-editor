import Foundation
import Markdown

/// Renders a swift-markdown tree to an HTML fragment.
///
/// swift-markdown ships its own `HTMLFormatter`, but it flattens headings to
/// plain text (losing inline formatting), emits no heading anchors, and does
/// not escape text or code content. This renderer keeps the same GFM coverage
/// — tables with alignment, task lists, strikethrough — and fixes those gaps.
/// The output is styled by `PreviewPage.stylesheet`.
struct MarkdownHTMLRenderer {
    private var output = ""
    private var headingSlugs: [String: Int] = [:]

    // Per-table rendering state.
    private var columnAlignments: [Table.ColumnAlignment?] = []
    private var tableColumnIndex = 0
    private var inTableHead = false

    static func renderFragment(of document: Document) -> String {
        var renderer = MarkdownHTMLRenderer()
        renderer.renderChildren(document)
        return renderer.output
    }

    // MARK: - Dispatch

    private mutating func render(_ markup: Markup) {
        switch markup {
        // MARK: Blocks

        case let heading as Heading:
            output += "<h\(heading.level) id=\"\(uniqueSlug(for: heading.plainText))\">"
            renderChildren(heading)
            output += "</h\(heading.level)>\n"

        case let codeBlock as CodeBlock:
            if let language = codeBlock.language, !language.isEmpty {
                output += "<pre><code class=\"language-\(escapeAttribute(language))\">"
            } else {
                output += "<pre><code>"
            }
            output += escape(codeBlock.code)
            output += "</code></pre>\n"

        case let blockQuote as BlockQuote:
            output += "<blockquote>\n"
            renderChildren(blockQuote)
            output += "</blockquote>\n"

        case is UnorderedList:
            output += "<ul>\n"
            renderChildren(markup)
            output += "</ul>\n"

        case let orderedList as OrderedList:
            let start = orderedList.startIndex == 1 ? "" : " start=\"\(orderedList.startIndex)\""
            output += "<ol\(start)>\n"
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
            renderChildren(listItem)
            output += "</li>\n"

        case let table as Table:
            columnAlignments = table.columnAlignments
            output += "<table>\n"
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
            output += htmlBlock.rawHTML

        case is ThematicBreak:
            output += "<hr />\n"

        case let paragraph as Paragraph:
            output += "<p>"
            renderChildren(paragraph)
            output += "</p>\n"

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
            if let destination = link.destination, !destination.isEmpty {
                output += " href=\"\(escapeAttribute(destination))\""
            }
            if let title = link.title, !title.isEmpty {
                output += " title=\"\(escapeAttribute(title))\""
            }
            output += ">"
            renderChildren(link)
            output += "</a>"

        case let image as Image:
            output += "<img"
            if let source = image.source, !source.isEmpty {
                output += " src=\"\(escapeAttribute(source))\""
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
            output += inlineHTML.rawHTML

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
