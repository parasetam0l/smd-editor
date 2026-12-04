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
