# emdi

A tiny, fast, good-looking Markdown viewer for macOS. Double-click a `.md`, read it beautifully. That's it.

<p align="center">
  <img src="docs/screenshot.png" width="620" alt="emdi showing a Markdown document with syntax-highlighted code, a task list, a table and find-in-page">
</p>

Native Swift + AppKit, rendering with [cmark-gfm](https://github.com/swiftlang/swift-cmark) (GitHub's parser) into a `WKWebView`. The whole app is under 1 MB.

- **GitHub-flavored Markdown**: tables, task lists, ~~strikethrough~~, autolinks, footnotes
- **Live reload**: edit in your editor, emdi updates in place and keeps your scroll position
- **Syntax highlighting** for fenced code in 36 languages, with Xcode-style light and dark colors
- **Find** (⌘F, ⌘G / ⇧⌘G) with every match highlighted and a match counter
- **Quick Look**: press space in Finder to see the rendered page, with syntax colors and local images, syntax colors included (local images aren't shown there)
- **Light & dark mode**, print / PDF (⌘P), zoom (⌘= / ⌘- / ⌘0), tabs, Open Recent
- **Read-only and safe**: scripts inside documents never run

Requires macOS 14 or later.

## Build & install

```sh
make            # → build/emdi.app (signed with SIGN_ID from local.mk, else ad-hoc)
make install    # copy to /Applications, register the app and its Quick Look extension
make default    # install + make emdi the default app for .md files
make run FILE=notes.md
```

If Finder's space-bar preview shows a generic file icon after installing (or after changing the bundle ID), relaunch Finder with `killall Finder`. Finder caches Quick Look extensions in-process, and `qlmanage -r` doesn't clear that cache.

## Release

`make release` builds a universal binary, signs it with your Developer ID (hardened runtime), notarizes and staples it, and writes `build/emdi-<version>.zip`. It needs an untracked `local.mk`:

```make
SIGN_ID        := Developer ID Application: Your Name (ABCDE12345)   # see `security find-identity -p codesigning`
NOTARY_PROFILE := emdi-notary
```

…and a notarytool keychain profile, created once:

```sh
xcrun notarytool store-credentials emdi-notary --apple-id you@example.com --team-id ABCDE12345
```

## Layout

| File | Role |
| --- | --- |
| `Sources/EmdiCore/Markdown.swift` | cmark-gfm → HTML (shared) |
| `Sources/EmdiCore/Page.swift` | HTML shell + resource loading (shared) |
| `Sources/emdi/MarkdownDocument.swift` | `NSDocument`: reads the file, watches it for changes |
| `Sources/emdi/ViewerWindowController.swift` | window + `WKWebView`, links, find, zoom, print |
| `Sources/emdi/Template.swift` | in-page script: anchors, live update, highlighting, find |
| `Sources/emdi/FindBar.swift` | the floating find field |
| `Sources/emdi/MainMenu.swift` | menus, incl. Open Recent |
| `Sources/emdiQL/PreviewProvider.swift` | Quick Look extension (`emdi.app/Contents/PlugIns`) |
| `Resources/style.css` | **all of the look**: tweak it and re-run `make install` |
| `Resources/highlight.min.js` | highlight.js 11.11.1, vendored |
| `Resources/Info.plist`, `Resources/QuickLook/` | bundle metadata, document type, extension config |
| `docs/showcase.md` | the document in the screenshot |

## License

[MIT](LICENSE). Bundled third-party code (cmark-gfm, highlight.js) is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
