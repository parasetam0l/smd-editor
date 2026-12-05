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
        \(findScript)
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

/* Find-in-preview highlights (see findScript). */
.smd-find {
  background-color: rgba(250, 202, 78, 0.40);
  border-radius: 2px;
}
.smd-find.smd-active {
  background-color: var(--link);
  color: #fff;
}
"""#

    /// In-preview find/replace support for preview mode: wraps matches in
    /// `span.smd-find` marks, walks them with `smdStep`, clears on hide.
    static let findScript = #"""
(function () {
  window.smdMarks = [];
  window.smdActive = -1;

  // Marks every match inside one text node (and the suffixes the marks
  // create), so a node holding several matches is fully covered.
  function markText(node, q, caseSensitive) {
    var marks = window.smdMarks;
    while (node && node.nodeType === 3) {
      var text = node.nodeValue;
      var hay = caseSensitive ? text : text.toLowerCase();
      var needle = caseSensitive ? q : q.toLowerCase();
      var f = hay.indexOf(needle);
      if (f === -1) return;
      var span = document.createElement('span');
      span.className = 'smd-find';
      span.textContent = text.substring(f, f + q.length);
      var range = document.createRange();
      range.setStart(node, f);
      range.setEnd(node, f + q.length);
      range.surroundContents(span);
      marks.push(span);
      node = span.nextSibling;
    }
  }

  window.smdClear = function () {
    var spans = document.querySelectorAll('span.smd-find');
    for (var i = 0; i < spans.length; i++) {
      var s = spans[i];
      if (s.parentNode) {
        s.parentNode.replaceChild(document.createTextNode(s.textContent), s);
        s.parentNode.normalize();
      }
    }
    window.smdMarks = [];
    window.smdActive = -1;
  };

  window.smdSetQuery = function (q, caseSensitive) {
    window.smdClear();
    if (!q) return;
    // Collect text nodes first: marking splits nodes and would confuse a
    // live TreeWalker.
    var nodes = [];
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
    while (walker.nextNode()) nodes.push(walker.currentNode);
    for (var i = 0; i < nodes.length; i++) {
      markText(nodes[i], q, caseSensitive);
    }
    if (window.smdMarks.length) window.smdStep(1);
  };

  window.smdStep = function (dir) {
    var marks = window.smdMarks;
    if (!marks.length) return;
    if (window.smdActive >= 0 && marks[window.smdActive]) {
      marks[window.smdActive].classList.remove('smd-active');
    }
    window.smdActive = (window.smdActive + dir + marks.length) % marks.length;
    var m = marks[window.smdActive];
    m.classList.add('smd-active');
    m.scrollIntoView({ block: 'center', behavior: 'auto' });
  };
})();
"""#

    /// Inline scroll-sync bridge. Reports the top visible source line to Swift
    /// and exposes `smdScrollToLine(line)` so Swift can drive the preview.
    static let syncScript = #"""
(function () {
  var blocks = Array.prototype.slice.call(document.querySelectorAll('[data-line]'));
  var suppressUntil = 0;

  function lineOf(el) { return parseInt(el.getAttribute('data-line'), 10); }

  function blockTop(i) { return blocks[i].getBoundingClientRect().top + window.scrollY; }

  // The anchor at scrollY: the top visible block, the next block's source
  // line, and how far through the block we are (0..1). Both sync directions
  // carry the fraction so the panes glide together instead of snapping
  // block-to-block, which read as flicker on the code side.
  function anchorAt(scrollY) {
    if (!blocks.length) return { line: 1, nextLine: 2, frac: 0 };
    var cur = 0;
    for (var i = 0; i < blocks.length; i++) {
      if (blockTop(i) <= scrollY + 8) { cur = i; } else { break; }
    }
    var top = blockTop(cur);
    var nextTop = cur + 1 < blocks.length ? blockTop(cur + 1) : top + blocks[cur].offsetHeight;
    var span = Math.max(1, nextTop - top);
    var frac = Math.min(1, Math.max(0, (scrollY - top) / span));
    var nextLine = cur + 1 < blocks.length
      ? lineOf(blocks[cur + 1]) : lineOf(blocks[cur]) + 1;
    return { line: lineOf(blocks[cur]), nextLine: nextLine, frac: frac };
  }

  var ticking = false;
  window.addEventListener('scroll', function () {
    if (Date.now() < suppressUntil || ticking) return;
    ticking = true;
    requestAnimationFrame(function () {
      ticking = false;
      if (Date.now() < suppressUntil) return;
      var a = anchorAt(window.scrollY);
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.smd) {
        window.webkit.messageHandlers.smd.postMessage({
          type: 'scroll', line: a.line, nextLine: a.nextLine,
          frac: Math.round(a.frac * 1000) / 1000
        });
      }
    });
  }, { passive: true });

  window.smdScrollToLine = function (line, frac) {
    suppressUntil = Date.now() + 350;
    if (!blocks.length) { window.scrollTo(0, 0); return; }
    var cur = 0;
    for (var i = 0; i < blocks.length; i++) {
      if (lineOf(blocks[i]) <= line) { cur = i; } else { break; }
    }
    var top = blockTop(cur);
    var nextTop = cur + 1 < blocks.length ? blockTop(cur + 1) : top + blocks[cur].offsetHeight;
    // The editor's top is `frac` down its top line; that line sits
    // (line - blockLine + frac) lines into a (nextLine - blockLine)-line
    // block. Map that fraction onto the block's rendered height.
    var bl = lineOf(blocks[cur]);
    var nl = cur + 1 < blocks.length ? lineOf(blocks[cur + 1]) : bl + 1;
    var within = Math.min(1, Math.max(0, (line - bl + (frac || 0)) / Math.max(1, nl - bl)));
    var target = top + within * (nextTop - top);
    if (Math.abs(target - window.scrollY) < 2) return;
    window.scrollTo(0, target);
  };
})();
"""#
}
