# sMarkdown Editor sample

A smoke test for the **phase 2 viewer** — everything below is parsed by
swift-markdown and rendered by our own HTML renderer.

## Text formatting

**bold**, *italic*, ***both at once***, ~~struck through~~, `inline code`,
and a [link](https://example.com "with a title").

Press <kbd>Cmd</kbd>+<kbd>S</kbd> to save — that's raw HTML passing through,
just like on GitHub.

## Task lists

- [x] Parse markdown with cmark-gfm
- [x] Render to HTML with our own renderer
- [ ] Syntax-highlighted source editor (phase 3)
- [ ] Scroll sync (phase 4)

## Tables

| Syntax | Description | Alignment |
|--------|:-----------:|----------:|
| Header | Title       | Centered  |
| Paragraph | Text      | Default   |
| Row    | Cell        | Right     |

## Code

```swift
struct Greeter {
    let name: String
    func greet() -> String { "Hello, \(name)!" }
}
```

Escaping check, inside and outside code: `a < b && c > d` vs plain text
a < b && c > d — both must appear literally.

## Quotes & rules

> "Simplicity is the ultimate sophistication."

---

1. Ordered
2. lists
   - with nested bullets
3. work too
