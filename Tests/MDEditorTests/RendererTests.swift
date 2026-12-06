import Markdown
import Testing

@testable import md_editor

// Regression tests for the HTML renderer. These lock in the fidelity gaps we
// fixed relative to swift-markdown's built-in HTMLFormatter: heading inline
// formatting, HTML escaping, heading anchors, table alignment, task lists.

@Test func headingKeepsInlineFormattingAndGetsAnId() {
    let html = render("## A *fancy* **heading**")
    #expect(html.contains(#"<h2 id="a-fancy-heading" data-line="1">A <em>fancy</em> <strong>heading</strong></h2>"#))
}

@Test func textAndCodeAreEscaped() {
    let html = render("a < b & c > d\n\n```swift\nif (a < b) {}\n```")
    #expect(html.contains("a &lt; b &amp; c &gt; d"))
    // Fenced code keeps its trailing newline, per cmark.
    #expect(html.contains(#"class="language-swift">if (a &lt; b) {}"#))
    #expect(html.contains("</code></pre>"))
}

@Test func tablesGetAlignmentClasses() {
    let html = render("| A | B |\n|:--|--:|\n| 1 | 2 |")
    #expect(html.contains(#"<th class="align-left">A</th>"#))
    #expect(html.contains(#"<th class="align-right">B</th>"#))
    #expect(html.contains(#"<td class="align-right">2</td>"#))
}

@Test func taskListsRenderCheckboxes() {
    let html = render("- [x] done\n- [ ] todo")
    #expect(html.contains("task-list-item"))
    #expect(html.contains(#"checked="""#))
    #expect(html.contains("done"))
    #expect(html.contains("todo"))
}

@Test func taskItemsKeepTheirLabelOnTheCheckboxLine() {
    let html = render("- [x] done\n- [ ] todo")
    // A tight item has no paragraph wrapper, so the label stays on the line
    // the checkbox is on instead of dropping into a block below it.
    #expect(!html.contains("<p>"))
    #expect(html.contains(#"checked="" /> done</li>"#))
    #expect(html.contains(#"disabled="" /> todo</li>"#))
}

@Test func looseItemsKeepTheirParagraphs() {
    let html = render("- first\n\n  second\n\n- other")
    #expect(html.contains("<p>"))
}

@Test func linksCarryDestinationAndTitle() {
    let html = render(#"[click](https://example.com "the title")"#)
    #expect(html.contains(#"href="https://example.com""#))
    #expect(html.contains(#"title="the title""#))
}

@Test func duplicateHeadingSlugsAreDeduplicated() {
    let html = render("# Same\n\n# Same")
    #expect(html.contains(#"<h1 id="same" data-line="1">"#))
    #expect(html.contains(#"<h1 id="same-1" data-line="3">"#))
}

@Test func topLevelBlocksGetSourceLineAnchors() {
    // "# Title" on line 1, blank line 2, "Some text." on line 3, blank 4, list on 5.
    let html = render("# Title\n\nSome text.\n\n- item")
    #expect(html.contains(#"<h1 id="title" data-line="1">"#))
    #expect(html.contains(#"<p data-line="3">"#))
    #expect(html.contains(#"<ul data-line="5">"#))
    // Nested blocks must NOT carry anchors (only top-level ones do).
    #expect(!html.contains(#"<li data-line="#))
}

private func render(_ markdown: String) -> String {
    MarkdownHTMLRenderer.renderFragment(of: Document(parsing: markdown))
}

// MARK: URL policy (production-readiness audit P0-1)

@Test func linkDestinationsFollowPurposePolicy() {
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("javascript:alert(1)") == nil)
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("data:text/html,x") == nil)
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("vbscript:x") == nil)
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("https://example.com/a")
            == "https://example.com/a")
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("mailto:a@b.c") == "mailto:a@b.c")
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("relative/path.md")
            == "relative/path.md")
    #expect(MarkdownHTMLRenderer.validatedLinkDestination("#section") == "#section")
}

@Test func imageSourcesFollowPurposePolicy() {
    #expect(MarkdownHTMLRenderer.validatedImageSource("data:image/png;base64,AAAA") != nil)
    #expect(MarkdownHTMLRenderer.validatedImageSource("data:image/svg+xml,<svg/>") == nil)
    #expect(MarkdownHTMLRenderer.validatedImageSource("javascript:x") == nil)
    #expect(MarkdownHTMLRenderer.validatedImageSource("https://example.com/a.png") != nil)
    #expect(MarkdownHTMLRenderer.validatedImageSource("images/a.png") == "images/a.png")
    #expect(MarkdownHTMLRenderer.validatedImageSource("file:///tmp/a.png") != nil)
}

@Test func renderedLinksAndImagesDropUnsafeUrls() {
    let html = render("[x](javascript:alert(1))\n\n![y](data:text/html,<script>)")
    #expect(!html.contains("javascript:"))
    #expect(!html.contains("data:text/html"))
    // The dead link and the image stay, inert.
    #expect(html.contains("<a>x</a>"))
    #expect(html.contains("<img"))
}

@Test func codeSamplesKeepTheirLiteralAttributes() {
    // The URL policy runs on markup only. A code sample that quotes an unsafe
    // href is text, and scanning the whole fragment used to delete characters
    // out of what the reader sees.
    let fenced = render("```\n<a href=\"javascript:alert(1)\">x</a>\n```")
    #expect(fenced.contains(#"href="javascript:alert(1)""#))

    let inline = render(#"See `<a href="javascript:alert(1)">x</a>`."#)
    #expect(inline.contains(#"href="javascript:alert(1)""#))
}

@Test func rawHtmlIsNeutralizedWhereItIsEmitted() {
    // Not by a second pass over the fragment: the emit site applies it.
    let html = render(#"<a href="javascript:alert(1)">x</a>"#)
    #expect(!html.contains("javascript:"))
    #expect(html.contains("<a>x</a>"))
}

@Test func pageGivesTheDocumentNoScriptAndKeepsTheBridgeOut() {
    let page = PreviewPage.html(markdown: "# Title\n\ntext")
    #expect(page.contains("Content-Security-Policy"))
    #expect(page.contains("script-src 'none'"))
    // The bridge arrives as an injected user script instead, so the policy
    // cannot disarm scroll sync and find marks along with the document.
    #expect(!page.contains("smarkdownSetQuery"))
    #expect(PreviewPage.bridgeScript.contains("smarkdownSetQuery"))
    #expect(PreviewPage.bridgeScript.contains("smarkdownScrollToLine"))

    // Raw HTML stays supported on the owner's decision: it reaches the page,
    // where the policy leaves it inert rather than being stripped.
    #expect(PreviewPage.html(markdown: "<script>window.pwned = 1</script>")
        .contains("window.pwned"))
}

@Test func rawHtmlBlocksGetTheSamePolicy() {
    let fragment = render(#"<a href="javascript:alert(1)">x</a>"#)
    let neutralized = MarkdownHTMLRenderer.neutralizeUnsafeUrls(in: fragment)
    #expect(!neutralized.contains("javascript:"))
    #expect(neutralized.contains("<a>x</a>"))

    let safe = MarkdownHTMLRenderer.neutralizeUnsafeUrls(
        in: render(#"<a href="https://example.com">x</a>"#))
    #expect(safe.contains(#"href="https://example.com""#))

    // The page template wires the backstop in.
    #expect(!PreviewPage.html(markdown: #"<img src="javascript:x">"#)
        .contains("javascript:"))
}


// MARK: Remote content policy

@Test func remoteImagesAreBlockedUnlessTheReaderEnablesThem() {
    let blocked = PreviewPage.contentSecurityPolicy(allowsRemoteImages: false)
    #expect(blocked.contains("img-src data: file:"))
    #expect(!blocked.contains("https:"))
    #expect(!blocked.contains("http:"))

    let allowed = PreviewPage.contentSecurityPolicy(allowsRemoteImages: true)
    #expect(allowed.contains("img-src https: data: file:"))
    // Even when remote images are enabled, plaintext is not.
    #expect(!allowed.contains("http:"))
}

@Test func thePreviewUsesTheBlockedPolicyByDefault() {
    let page = PreviewPage.html(markdown: "# Title\n\ntext")
    #expect(page.contains(PreviewPage.contentSecurityPolicy(allowsRemoteImages: false)))
    #expect(!page.contains(#"img-src https:"#))
}

// MARK: - Structures that must not gain a paragraph wrapper

@Test func tightItemsWithNestedListsStayInline() {
    let html = render("- two\n  - nested")
    #expect(html.contains("<li>two<ul>"))
    #expect(!html.contains("<p>"))
}

@Test func looseListsWrapEveryItemInAParagraph() {
    let html = render("- first\n\n  second\n\n- other")
    #expect(html.contains("<li><p>other</p>"))
}

@Test func tasksInsideBlockquotesKeepTheirCheckbox() {
    let html = render("> - [x] inner")
    #expect(html.contains("task-list-item"))
    #expect(html.contains(#"checked="""#))
    #expect(!html.contains("[x]"))
}

@Test func looseTaskItemsKeepTheCheckboxInsideTheirParagraph() {
    let html = render("- [x] one\n\n- [x] two")
    #expect(html.contains(#"<p><input type="checkbox" disabled="" checked="" /> one</p>"#))
}

@Test func orderedListsKeepTheirStartNumber() {
    let html = render("5. five\n6. six")
    #expect(html.contains(#"<ol start="5""#))
}

// MARK: - Text fidelity

@Test func straightQuotesAndDashesSurvive() {
    let page = PreviewPage.html(markdown: "He said \"hello\" and 1--2")
    #expect(page.contains("\"hello\""))
    #expect(!page.contains("\u{201C}"))
    #expect(!page.contains("\u{2013}"))
}

@Test func emptyImageAltIsStillWritten() {
    let html = render("![](empty.png)")
    #expect(html.contains(#"alt="""#))
}

@Test func emptyLinkDestinationKeepsAnHref() {
    let html = render("[text]()")
    #expect(html.contains(#"<a href="">text</a>"#))
}

@Test func unicodeHeadingsKeepTheirLettersInTheAnchor() {
    let html = render("# Şablon başlık")
    #expect(html.contains(#"id="şablon-başlık""#))
}

@Test func escapedPipesStayInsideTableCellCode() {
    let html = render("| a |\n|---|\n| `x\\|y` |")
    #expect(html.contains("<code>x|y</code>"))
}
