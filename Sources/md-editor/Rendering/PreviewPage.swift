import Markdown

/// Builds the complete, self-contained HTML document loaded into the preview.
///
/// Everything is inlined — no external fonts, scripts or CDNs — so the preview
/// works offline and loads instantly.
enum PreviewPage {
    static func html(markdown: String) -> String {
        let document = Document(parsing: markdown)
        let fragment = MarkdownHTMLRenderer.renderFragment(of: document)
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(stylesheet)
        </style>
        </head>
        <body>
        <article class="markdown-body">
        \(fragment)
        </article>
        </body>
        </html>
        """
    }

    // GitHub-flavored look, light and dark. Kept in one place so the renderer
    // and the styles evolve together.
    static let stylesheet = #"""
* { box-sizing: border-box; }

:root { color-scheme: light dark; }

body {
  margin: 0;
  padding: 24px 28px 64px;
  font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", "Helvetica Neue", Arial, sans-serif;
  color: #1f2328;
  background-color: #ffffff;
  -webkit-font-smoothing: antialiased;
}

.markdown-body { overflow-wrap: break-word; }
.markdown-body > *:first-child { margin-top: 0; }
.markdown-body > *:last-child { margin-bottom: 0; }

h1, h2, h3, h4, h5, h6 {
  margin-top: 24px;
  margin-bottom: 16px;
  font-weight: 600;
  line-height: 1.25;
}
h1, h2 { padding-bottom: .3em; border-bottom: 1px solid #d8dee4; }
h1 { font-size: 2em; }
h2 { font-size: 1.5em; }
h3 { font-size: 1.25em; }
h4 { font-size: 1em; }
h5 { font-size: .875em; }
h6 { font-size: .85em; color: #59636e; }

p, blockquote, ul, ol, dl, table, pre, details { margin-top: 0; margin-bottom: 16px; }

a { color: #0969da; text-decoration: none; }
a:hover { text-decoration: underline; }

strong { font-weight: 600; }

img { max-width: 100%; }

hr { height: 0; border: 0; border-top: 2px solid #d8dee4; }

blockquote {
  padding: 0 1em;
  color: #59636e;
  border-left: .25em solid #d1d9e0;
}
blockquote > :first-child { margin-top: 0; }
blockquote > :last-child { margin-bottom: 0; }

ul, ol { padding-left: 2em; }
li { margin-top: .25em; }

li.task-list-item { list-style-type: none; }
li.task-list-item input[type="checkbox"] {
  margin: 0 .2em .25em -1.6em;
  vertical-align: middle;
}

code, pre, kbd {
  font-family: ui-monospace, SFMono-Regular, "SF Mono", Menlo, Consolas, monospace;
}

.markdown-body code {
  padding: .2em .4em;
  margin: 0;
  font-size: 85%;
  white-space: break-spaces;
  background-color: rgba(175, 184, 193, .2);
  border-radius: 6px;
}

.markdown-body pre {
  padding: 16px;
  overflow-x: auto;
  font-size: 85%;
  line-height: 1.45;
  background-color: #f6f8fa;
  border-radius: 6px;
}

.markdown-body pre code {
  padding: 0;
  margin: 0;
  background: transparent;
  white-space: pre;
  display: block;
  overflow-x: auto;
}

kbd {
  display: inline-block;
  padding: .15em .4em;
  font-size: 80%;
  line-height: 1;
  color: #1f2328;
  background-color: #f6f8fa;
  border: 1px solid #d1d9e0;
  border-bottom-width: 2px;
  border-radius: 6px;
}

table {
  display: block;
  width: max-content;
  max-width: 100%;
  overflow: auto;
  border-spacing: 0;
  border-collapse: collapse;
}

th, td {
  padding: 6px 13px;
  border: 1px solid #d1d9e0;
}

th { font-weight: 600; background-color: #f6f8fa; }

tbody tr:nth-child(2n) { background-color: #f6f8fa; }

.align-left { text-align: left; }
.align-center { text-align: center; }
.align-right { text-align: right; }

@media (prefers-color-scheme: dark) {
  body { color: #e6edf3; background-color: #0d1117; }

  h1, h2 { border-bottom-color: #3d444d; }
  h6 { color: #9198a1; }

  a { color: #4493f8; }

  hr { border-top-color: #3d444d; }

  blockquote { color: #9198a1; border-left-color: #3d444d; }

  .markdown-body code { background-color: rgba(110, 118, 129, .4); }
  .markdown-body pre { background-color: #151b23; }

  kbd { color: #e6edf3; background-color: #151b23; border-color: #3d444d; }

  th, td { border-color: #3d444d; }
  th { background-color: #151b23; }
  tbody tr:nth-child(2n) { background-color: #151b23; }
}
"""#
}
