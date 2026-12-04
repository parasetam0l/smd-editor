import Markdown

/// Builds the complete, self-contained HTML document loaded into the preview.
///
/// Everything is inlined — no external fonts, scripts or CDNs — so the preview
/// works offline and loads instantly. The stylesheet uses CSS custom properties
/// so the same rules serve light, dark, and system appearance; `theme` picks
/// which one is forced. A small inline script bridges scroll position to the
/// editor via `data-line` anchors (see `ScrollSyncController`).
enum PreviewPage {
    static func html(markdown: String, theme: Theme = .system) -> String {
        let document = Document(parsing: markdown)
        var fragment = MarkdownHTMLRenderer.renderFragment(of: document)
        if fragment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fragment = #"<div class="empty-state"><strong>Nothing to preview yet</strong><p>Start typing in the editor, or open a Markdown file.</p></div>"#
        }
        let themeAttr = theme == .system ? "" : " data-theme=\"\(theme.rawValue)\""
        return """
        <!DOCTYPE html>
        <html lang="en"\(themeAttr)>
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
        <script>
        \(syncScript)
        </script>
        </body>
        </html>
        """
    }

    // GitHub-flavored look driven by custom properties. Light values are the
    // default; dark applies via the media query (system) or [data-theme] (forced).
    static let stylesheet = #"""
* { box-sizing: border-box; }

:root {
  color-scheme: light dark;
  --bg: #fcfcfd;
  --fg: #1f2328;
  --muted: #59636e;
  --link: #0969da;
  --border: #d1d9e0;
  --divider: #d8dee4;
  --surface: #f4f4f7;
  --code-bg: rgba(175, 184, 193, 0.2);
}

@media (prefers-color-scheme: dark) {
  :root {
    --bg: #1b1b21;
    --fg: #e6edf3;
    --muted: #9198a1;
    --link: #4493f8;
    --border: #3a3a44;
    --divider: #3a3a44;
    --surface: #23232b;
    --code-bg: rgba(140, 145, 155, 0.25);
  }
}

:root[data-theme="dark"] {
  --bg: #1b1b21;
  --fg: #e6edf3;
  --muted: #9198a1;
  --link: #4493f8;
  --border: #3a3a44;
  --divider: #3a3a44;
  --surface: #23232b;
  --code-bg: rgba(140, 145, 155, 0.25);
}

:root[data-theme="light"] {
  --bg: #fcfcfd;
  --fg: #1f2328;
  --muted: #59636e;
  --link: #0969da;
  --border: #d1d9e0;
  --divider: #d8dee4;
  --surface: #f4f4f7;
  --code-bg: rgba(175, 184, 193, 0.2);
}

body {
  margin: 0;
  padding: 24px 28px 64px;
  font: 16px/1.6 -apple-system, BlinkMacSystemFont, "Segoe UI", "Helvetica Neue", Arial, sans-serif;
  color: var(--fg);
  background-color: var(--bg);
  -webkit-font-smoothing: antialiased;
}

.markdown-body { overflow-wrap: break-word; max-width: 880px; margin-left: auto; margin-right: auto; }

.empty-state { color: var(--muted); text-align: center; padding: 56px 24px; }
.empty-state strong { color: var(--fg); font-size: 1.1em; display: block; margin-bottom: 6px; }
.empty-state p { margin: 0; }
.markdown-body > *:first-child { margin-top: 0; }
.markdown-body > *:last-child { margin-bottom: 0; }

h1, h2, h3, h4, h5, h6 {
  margin-top: 24px;
  margin-bottom: 16px;
  font-weight: 600;
  line-height: 1.25;
}
h1, h2 { padding-bottom: .3em; border-bottom: 1px solid var(--divider); }
h1 { font-size: 2em; }
h2 { font-size: 1.5em; }
h3 { font-size: 1.25em; }
h4 { font-size: 1em; }
h5 { font-size: .875em; }
h6 { font-size: .85em; color: var(--muted); }

p, blockquote, ul, ol, dl, table, pre, details { margin-top: 0; margin-bottom: 16px; }

a { color: var(--link); text-decoration: none; }
a:hover { text-decoration: underline; }

strong { font-weight: 600; }

img { max-width: 100%; }

hr { height: 0; border: 0; border-top: 2px solid var(--divider); }

blockquote {
  padding: 0 1em;
  color: var(--muted);
  border-left: .25em solid var(--border);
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
  background-color: var(--code-bg);
  border-radius: 6px;
}

.markdown-body pre {
  padding: 16px;
  overflow-x: auto;
  font-size: 85%;
  line-height: 1.45;
  background-color: var(--surface);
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
  color: var(--fg);
  background-color: var(--surface);
  border: 1px solid var(--border);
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
  border: 1px solid var(--border);
}

th { font-weight: 600; background-color: var(--surface); }

tbody tr:nth-child(2n) { background-color: var(--surface); }

.align-left { text-align: left; }
.align-center { text-align: center; }
.align-right { text-align: right; }
"""#

    /// Inline scroll-sync bridge. Reports the top visible source line to Swift
    /// and exposes `smdScrollToLine(line)` so Swift can drive the preview.
    static let syncScript = #"""
(function () {
  var blocks = Array.prototype.slice.call(document.querySelectorAll('[data-line]'));
  var suppressUntil = 0;

  function lineOf(el) { return parseInt(el.getAttribute('data-line'), 10); }

  function nearestLine(scrollY) {
    if (!blocks.length) return 1;
    var line = lineOf(blocks[0]);
    for (var i = 0; i < blocks.length; i++) {
      var top = blocks[i].getBoundingClientRect().top + window.scrollY;
      if (top <= scrollY + 8) { line = lineOf(blocks[i]); } else { break; }
    }
    return line;
  }

  var ticking = false;
  window.addEventListener('scroll', function () {
    if (Date.now() < suppressUntil || ticking) return;
    ticking = true;
    requestAnimationFrame(function () {
      ticking = false;
      if (Date.now() < suppressUntil) return;
      var msg = { type: 'scroll', line: nearestLine(window.scrollY) };
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.smd) {
        window.webkit.messageHandlers.smd.postMessage(msg);
      }
    });
  }, { passive: true });

  window.smdScrollToLine = function (line) {
    suppressUntil = Date.now() + 350;
    var target = null;
    for (var i = 0; i < blocks.length; i++) {
      if (lineOf(blocks[i]) <= line) { target = blocks[i]; } else { break; }
    }
    if (target) {
      target.scrollIntoView({ block: 'start', behavior: 'auto' });
    } else {
      window.scrollTo(0, 0);
    }
  };
})();
"""#
}
