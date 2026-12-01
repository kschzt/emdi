# Field Notes: Shipping 0.2

A **tiny**, *fast* viewer that renders Markdown the way it deserves — with `cmark-gfm`, real typography, and [live reload](#whats-new). Press <kbd>⌘</kbd><kbd>F</kbd> to find, ~~squint~~ read.

## What's new

- [x] Syntax highlighting for 36 languages
- [x] Find with every match highlighted
- [x] Quick Look preview in Finder
- [ ] Mermaid diagrams[^1]

> Simplicity is prerequisite for reliability. — Edsger W. Dijkstra

```swift
struct Renderer {
    let source: String
    func render(theme: Theme = .auto) -> String {
        Markdown.html(source)   // GitHub-flavored, via cmark-gfm
    }
}
```

| Action        | Shortcut | Since |
|:--------------|:--------:|------:|
| Find          | ⌘F       | 0.2   |
| Next match    | ⌘G       | 0.2   |
| Zoom in / out | ⌘= / ⌘-  | 0.1   |
| Print to PDF  | ⌘P       | 0.1   |

[^1]: Maybe. Keep it simple.
