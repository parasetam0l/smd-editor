# sMarkdown Editor

A lightweight, fast Markdown editor and viewer for macOS. Native SwiftUI + AppKit — no Electron, no web runtime.

<img src="Resources/AppIcon-src.png" width="128" alt="sMarkdown Editor">

## Features

- **Three view modes** (PhpStorm-style): Source, Split, and Preview.
- **Live syntax highlighting** in the source editor (headings, emphasis, code, links, lists, quotes; fence-aware and `snake_case`-safe).
- **Find & replace** from the Edit menu: live match counts, case matching, and marks that follow the text in the preview.
- **GitHub-Flavored rendering**: tables with alignment, task lists, strikethrough, fenced code, autolinks — parsed by Apple's `swift-markdown` (cmark-gfm) and rendered by our own HTML renderer.
- **Anchor-based scroll sync** between editor and preview (toggleable), with echo suppression so the two panes never chase each other.
- **Light / Dark / Auto themes** applied to both editor and preview; follows the system and re-themes live.
- **Export & print**: save as standalone HTML or PDF, or print — rendered through an offscreen WebView so it works in any mode.
- **Document workflow** owned by the app: one window per file, open/save, recent files, an unsaved-changes guard on close and quit, and crash recovery — dirty buffers are snapshotted and offered back after an interrupted session.
- **Word & character count** status bar.
- **Text size** for both panes — the editor's font and the preview's zoom move together — set from the status bar or Settings, with a Reset once it leaves the default.
- **App icon**, document-type registration (`.md` owned, `.txt` offered), and a reproducible build.
- **Auto-updates** from GitHub Releases via Sparkle: checks once a day and offers new versions, verifying each download's EdDSA signature before installing.
- **Remote content off by default**: a received document cannot phone home just by being opened. Images are loaded on request from Settings.

## Build & run

Requires Xcode (Swift 6.2+ toolchain), macOS 26+ — the chrome uses the system Liquid Glass APIs — and `xcodegen` (`brew install xcodegen`), which generates the Quick Look extension project during `make app`.

```sh
make run    # builds "build/sMarkdown Editor.app" and opens it
make app    # build only
make test   # run the test suite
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

The renderer is isolated behind `PreviewPage.html(markdown:theme:allowsRemoteImages:)`, so the parser could be swapped without touching the UI.

## Project layout

```
Sources/md-editor/
  App.swift                 app delegate, menu bar, window lifecycle
  DocumentView.swift        view modes, toolbar, status bar
  MarkdownDocument.swift    buffer, encoding/BOM round-trip, safe save
  RecoveryStore.swift       crash snapshots for dirty and untitled buffers
  Theme.swift               theme + editor palette
  Editor/                   NSTextView editor, highlighter, sync, line index
  Rendering/                HTML renderer + preview page/CSS/sync script
  Views/                    WKWebView preview
  Exporting/                HTML/PDF/print
Tests/MDEditorTests/        renderer, document, recovery and style tests
Scripts/                    bundle, install, Quick Look, icon, screen capture
```

## Known limits / next steps

- **Signing & releases**: releases are built, Developer ID signed, notarized and stapled, and packaged into a DMG by the **Release** GitHub Actions workflow (see [docs/RELEASING.md](docs/RELEASING.md)). Locally, `Scripts/make-app.sh` signs with the first Developer ID identity it finds (ad-hoc otherwise) under the hardened runtime and fails if strict verification does not pass; a locally built, un-notarized copy downloaded from elsewhere is refused by Gatekeeper.
- **No sandbox**: the app is not sandboxed, so it writes wherever the open and save panels point. Only the Quick Look extension carries `com.apple.security.app-sandbox`.
- **Large files**: up to 32 MB is accepted, but highlighting and word counts still run over the whole document on the main thread, so a multi-megabyte file will feel slow while typing.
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

- `./Scripts/capture-golden.sh <out.png>` grabs the running window to a PNG for a
  before/after comparison (the app must be running and Screen Recording
  granted). Screenshots are not committed.
- View modes are on ⌘1 / ⌘2 / ⌘3 (View menu). Appearance, text size, scroll
  sync and remote image loading live in Settings (⌘,).
