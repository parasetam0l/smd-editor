# sMD Editor

A lightweight, fast Markdown editor and viewer for macOS. Native SwiftUI + AppKit — no Electron, no web runtime.

![sMD Editor](Resources/AppIcon-src.png)

## Features

- **Three view modes** (PhpStorm-style): Source, Split, and Preview.
- **Live syntax highlighting** in the source editor (headings, emphasis, code, links, lists, quotes; fence-aware and `snake_case`-safe).
- **GitHub-Flavored rendering**: tables with alignment, task lists, strikethrough, fenced code, autolinks — parsed by Apple's `swift-markdown` (cmark-gfm) and rendered by our own HTML renderer.
- **Anchor-based scroll sync** between editor and preview (toggleable), with echo suppression so the two panes never chase each other.
- **Light / Dark / Auto themes** applied to both editor and preview; follows the system and re-themes live.
- **Export & print**: save as standalone HTML or PDF, or print — rendered through an offscreen WebView so it works in any mode.
- **Document workflow** from `DocumentGroup`: open/save, autosave, tabs, recent files, unsaved-changes guard.
- **Word & character count** status bar.
- **App icon**, document-type registration (`.md` / `.txt`), and a reproducible build.

## Build & run

Requires Xcode (Swift 6+ toolchain) and macOS 14+.

```sh
make run    # builds "build/sMD Editor.app" and opens it
make app    # build only
make test   # run the renderer test suite
```

Or open `.md` files directly — the app registers as a Markdown editor.

## Architecture

| Layer | Implementation |
|---|---|
| Parsing | [`swift-markdown`](https://github.com/swiftlang/swift-markdown) — Apple's binding of cmark-gfm (CommonMark + GFM) |
| Rendering | Own AST → HTML renderer (`Sources/md-editor/Rendering/`) with inlined GitHub-style CSS; shown in a `WKWebView` |
| Editing | `NSTextView` wrapper (`Sources/md-editor/Editor/`) with debounced, in-place regex highlighting |
| Sync | `ScrollSyncController` maps editor lines to `data-line` anchors in the preview |
| Export | Offscreen `WKWebView` → `createPDF` / `printOperation`; HTML written directly |

The renderer is isolated behind `PreviewPage.html(markdown:theme:)`, so the parser could be swapped without touching the UI.

## Project layout

```
Sources/md-editor/
  App.swift                 DocumentGroup scene + File-menu commands
  DocumentView.swift        view modes, toolbar, status bar
  MarkdownDocument.swift    FileDocument (open/save/autosave)
  Theme.swift               theme + editor palette
  Editor/                   NSTextView editor, highlighter, sync, line index
  Rendering/                HTML renderer + preview page/CSS/sync script
  Views/                    WKWebView preview
  Exporting/                HTML/PDF/print
Tests/MDEditorTests/        renderer regression tests
Scripts/                    make-app.sh (bundle), make-icon.sh (icns)
```

## Known limits / next steps

- **Signing**: the bundle is ad-hoc signed (`codesign -s -`), fine for local use. For distribution beyond this Mac, sign with a Developer ID and notarize.
- **Find/Replace** is not wired into the menu yet (the `NSTextView` find bar is available but not exposed as a command).
- Scroll sync is block-anchored (per top-level block), not per-line.

## Quick Look & default viewer

- A Quick Look preview extension lives in `QuickLookExtension/` (a data-based
  `QLPreviewProvider` that renders `.md` to HTML with the shared renderer).
  Generate its Xcode project with `xcodegen generate`, build it, then embed and
  sign it into the app with `./Scripts/make-quicklook.sh`.
- Quick Look only loads preview extensions from an installed app (e.g.
  `/Applications`); enable it in System Settings > Login Items & Extensions if
  macOS prompts.
- On first launch the app asks once to become the default `.md` viewer; macOS
  requires the user to confirm via Get Info > Open With > Change All.

## Development

- Visual baselines live in `Goldens/`. Regenerate one with
  `./Scripts/capture-golden.sh Goldens/<name>.png` (the app must be running
  and Screen Recording granted).
- View modes are on ⌘1 / ⌘2 / ⌘3 (View menu). Appearance and scroll sync
  live in the settings dialog (gear button, bottom right).
