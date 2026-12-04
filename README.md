# md-editor

A lightweight, fast Markdown viewer and editor for macOS. Native SwiftUI.

## Build & run

Requires Xcode (Swift 6+ toolchain), macOS 14+.

```sh
make run    # builds build/md-editor.app and opens it
make app    # build only
```

Or open `.md` files directly — the app registers as a Markdown editor.

## Roadmap

1. **Skeleton + documents** — app scaffold, open/save, tabs, recent files ✅
2. **Viewer** — GFM rendering (swift-markdown → HTML → WKWebView), themes
3. **Editor** — syntax highlighting, source/split/preview modes, word count
4. **Sync + export** — scroll sync, HTML/PDF export, polish
5. **Distribution** — signed .app / DMG (optional)
