import AppKit
import Markdown

/// Builds the complete, self-contained HTML document loaded into the preview.
///
/// Everything is inlined — no external fonts, scripts or CDNs — so the preview
/// works offline and loads instantly. The stylesheet uses CSS custom properties
/// so the same rules serve light, dark, and system appearance; `theme` picks
/// which one is forced. A content security policy leaves the document no
/// script at all; the bridge that reports scroll position to the editor over
/// `data-line` anchors is injected alongside it (see `bridgeScript`).
enum PreviewPage {
    /// The system accent as CSS hex, so find marks follow the user's
    /// primary colour instead of a baked-in hue.
    static let accentHex: String = {
        let c = NSColor.controlAccentColor.usingColorSpace(.sRGB) ?? .systemBlue
        return String(format: "#%02X%02X%02X",
                      Int(c.redComponent * 255),
                      Int(c.greenComponent * 255),
                      Int(c.blueComponent * 255))
    }()

    /// The preview's own scripts are injected as a user script (see
    /// `bridgeScript`), which a page's CSP does not govern, so the document
    /// can be given none: raw HTML in a markdown file cannot run script, open
    /// a subframe, or reach the network.
    ///
    /// Remote images are off by default. A single `![](https://…)` in a
    /// received file otherwise fires a request the instant the document is
    /// opened, leaking the reader's IP, the time, and the fact that this file
    /// was read — before anyone has looked at it. When enabled, only HTTPS is
    /// allowed: a plaintext beacon is readable on the path.
    static func contentSecurityPolicy(allowsRemoteImages: Bool) -> String {
        let images = allowsRemoteImages
            ? "img-src https: data: file:;"
            : "img-src data: file:;"
        return "default-src 'none'; script-src 'none'; "
            + "style-src 'unsafe-inline'; "
            + images
            + " font-src 'none'; connect-src 'none'; media-src 'none';"
            + " object-src 'none'; frame-src 'none'; base-uri 'none';"
            + " form-action 'none'"
    }

    /// Scroll sync and find marks, injected at document end. They live outside
    /// the document so `script-src 'none'` disarms the document's markup
    /// without disarming the preview's own bridge.
    static var bridgeScript: String {
        syncScript + "\n" + findScript
    }

    static func html(markdown: String, theme: Theme = .system,
                     allowsRemoteImages: Bool = false) -> String {
        // Smart punctuation is off: it rewrites straight quotes to curly ones
        // and -- to dashes, so the preview would show text the file does not
        // contain. GitHub does not do it either.
        let document = Document(parsing: markdown, options: [.disableSmartOpts])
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
        <meta http-equiv="Content-Security-Policy" content="\(contentSecurityPolicy(allowsRemoteImages: allowsRemoteImages))">
        <style>
        \(stylesheet)
        :root { --accent: \(Self.accentHex); }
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

    // GitHub-flavored look driven by custom properties. Light values are the
    // default; dark applies via the media query (system) or [data-theme] (forced).
    static let stylesheet = #"""
* { box-sizing: border-box; }

:root {
  color-scheme: light dark;
  /* Native thin scrollers instead of the wide legacy bar some Macs show;
     no custom ::-webkit-scrollbar, so overlay behaviour is kept. */
  scrollbar-width: thin;
  --bg: #fcfcfd;
  --fg: #1f2328;
  --muted: #59636e;
  --link: #0969da;
  --border: #d1d9e0;
  --divider: #d8dee4;
  --surface: #f4f4f7;
  --code-bg: rgba(175, 184, 193, 0.2);
  /* Fallback; Swift injects the real system accent on every load. */
  --accent: #0a84ff;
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

/* Find-in-preview highlights (see findScript). The accent is injected by
   Swift from the system accent so marks follow the user's primary colour. */
.smarkdown-find {
  background-color: color-mix(in srgb, var(--accent) 28%, transparent);
  border-radius: 2px;
}
.smarkdown-find.smarkdown-active {
  background-color: var(--accent);
  color: #fff;
}
"""#

    /// In-preview find/replace support for preview mode: wraps matches in
    /// `span.smarkdown-find` marks, walks them with `smarkdownStep`, clears on hide.
    static let findScript = #"""
(function () {
  window.smarkdownMarks = [];
  window.smarkdownActive = -1;

  // Marks every match inside one text node (and the suffixes the marks
  // create), so a node holding several matches is fully covered.
  function markText(node, q, caseSensitive) {
    var marks = window.smarkdownMarks;
    while (node && node.nodeType === 3) {
      var text = node.nodeValue;
      var hay = caseSensitive ? text : text.toLowerCase();
      var needle = caseSensitive ? q : q.toLowerCase();
      var f = hay.indexOf(needle);
      if (f === -1) return;
      var span = document.createElement('span');
      span.className = 'smarkdown-find';
      span.textContent = text.substring(f, f + q.length);
      var range = document.createRange();
      range.setStart(node, f);
      range.setEnd(node, f + q.length);
      range.surroundContents(span);
      marks.push(span);
      node = span.nextSibling;
    }
  }

  window.smarkdownClear = function () {
    var spans = document.querySelectorAll('span.smarkdown-find');
    for (var i = 0; i < spans.length; i++) {
      var s = spans[i];
      // Hold the parent: replaceChild detaches the span, so asking it for
      // its parent afterwards throws and would abort the whole clear -
      // which left stale marks on every query after the first.
      var p = s.parentNode;
      if (p) {
        p.replaceChild(document.createTextNode(s.textContent), s);
        p.normalize();
      }
    }
    window.smarkdownMarks = [];
    window.smarkdownActive = -1;
  };

  window.smarkdownSetQuery = function (q, caseSensitive) {
    window.smarkdownClear();
    if (!q) return;
    // Collect text nodes first: marking splits nodes and would confuse a
    // live TreeWalker.
    var nodes = [];
    var walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, null);
    while (walker.nextNode()) nodes.push(walker.currentNode);
    for (var i = 0; i < nodes.length; i++) {
      markText(nodes[i], q, caseSensitive);
    }
    // DOM surgery can leave spans detached (nodes split mid-walk); keep the
    // walk list to marks that are really in the document so prev/next never
    // steps onto a phantom.
    window.smarkdownMarks = window.smarkdownMarks.filter(function (m) {
      return m.isConnected;
    });
    if (window.smarkdownMarks.length) window.smarkdownStep(1);
  };

  window.smarkdownStep = function (dir) {
    var marks = window.smarkdownMarks;
    if (!marks.length) return;
    if (window.smarkdownActive >= 0 && marks[window.smarkdownActive]) {
      marks[window.smarkdownActive].classList.remove('smarkdown-active');
    }
    window.smarkdownActive = (window.smarkdownActive + dir + marks.length) % marks.length;
    var m = marks[window.smarkdownActive];
    m.classList.add('smarkdown-active');
    m.scrollIntoView({ block: 'center', behavior: 'auto' });
  };
})();
"""#

    /// Inline scroll-sync bridge. Reports the top visible source line to Swift
    /// and exposes `smarkdownScrollToLine(line)` so Swift can drive the preview.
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
      if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.smarkdown) {
        window.webkit.messageHandlers.smarkdown.postMessage({
          type: 'scroll', line: a.line, nextLine: a.nextLine,
          frac: Math.round(a.frac * 1000) / 1000
        });
      }
    });
  }, { passive: true });

  window.smarkdownScrollToLine = function (line, frac) {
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
