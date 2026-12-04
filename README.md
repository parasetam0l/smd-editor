# sMD Editor

A lightweight, fast Markdown viewer and editor for macOS. Native SwiftUI.

## Build & run

Requires Xcode (Swift 6+ toolchain), macOS 14+.

```sh
make run    # builds "build/sMD Editor.app" and opens it
make app    # build only
```

Or open `.md` files directly — the app registers as a Markdown editor.

## Architecture

- **Parsing**: [swift-markdown](https://github.com/swiftlang/swift-markdown) — Apple's binding of cmark-gfm, GitHub's reference implementation (CommonMark + GFM).
- **Rendering**: our own AST → HTML renderer (`Sources/md-editor/Rendering/`) with inlined GitHub-style CSS (light/dark), shown in a WKWebView.
- **Editing**: phase 3 brings a syntax-highlighted source editor with split view.

## Roadmap

1. **Skeleton + documents** — app scaffold, open/save, tabs, recent files ✅
2. **Viewer** — GFM rendering, light/dark themes, source/preview toggle
3. **Editor** — syntax highlighting, split view, word count
4. **Sync + export** — scroll sync, HTML/PDF export, polish
5. **Distribution** — signed .app / DMG (optional)
