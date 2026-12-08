# emdi

An **agentic Markdown viewer for macOS**. Open a spec, select the sentence that needs work, and tell your agent what to change. The edit appears in the document; a small bubble explains why. No side chat. No account needed just to read.

![A field guide on screen, with a revised table cell highlighted and the agent’s explanation beside it](docs/screenshots/result.png)

## Try it with Claude Code or Codex

1. Build emdi (`make app`, macOS 14+), then open a Markdown file with `open -a "$PWD/build/emdi.app" notes.md`. Start with a copy if you’re experimenting: revisions are saved **to the file**, not to a hidden draft.
2. Install and sign in to your preferred CLI. Choose **Edit → Comment Agent → Claude Code** or **Codex**. The default is **Off**. emdi uses the executable on your Mac; it doesn’t install a runtime or manage credentials.
3. Drag across a phrase and click **Comment…**, or press **⇧⌘M**. Try “Replace ‘soon’ with a measurable deadline.” Press Return. Only submitting sends the selected text, surrounding block, and instruction to the CLI, which may send them to its provider.
4. Keep reading. If you scroll away, **Show change** takes you back. **Compare** shows Before and After; **Undo this edit** reverts the passage when it still matches. If it changed again, emdi won’t overwrite the newer wording.

![Commenting directly on a passage](docs/screenshots/composer.png)

Built-in agents return a replacement and a brief editorial explanation. Select literal text within one paragraph, heading, list item or table cell. emdi checks the original file before applying a built-in revision. If delivery fails, the latest comment stays available to copy; a definitely-unsent comment can be edited and retried. An unconfirmed send is never retried automatically.

![Reviewing the explanation and passage comparison](docs/screenshots/compare.png)

## Connect your own agent

Choose **Edit → Comment Agent → Custom Script…** and select an executable you trust. emdi starts it once per submitted comment, without a shell, with the following JSON on stdin:

```json
{"path":"/path/to/notes.md","selection":"soon","context":"Release soon.","comment":"Give this a deadline."}
```

The script can answer a question or arrange an edit using an agent that already has context. For an edit, reread the named file, verify the passage still matches, and change only what was requested. Print the answer or a brief explanation on **stdout** and exit `0`; emdi displays it beside the passage. It **never** writes script stdout into Markdown. emdi watches the file for edits. If changes can’t be isolated to the selected passage, it won’t offer Undo for them.

Use stderr and a nonzero exit for errors. Exit `69` only when you **know nothing was sent**. Other failures after launch are treated as unconfirmed. Opening a document cannot select a script, grant it permissions, or trigger a request. A custom executable has your local account’s access: choose it as carefully as any other program you run.

### Link an already-running session (a standing seat)

The optional [`examples/standing-seat`](examples/standing-seat) is a local relay, not another agent. You need Python 3.8+ and an existing agent session that can monitor a foreground command’s output. The listener and emdi must run as the same macOS user.

1. In the **existing session**, give the agent the absolute path to the example and ask it to monitor `"/absolute/path/to/standing-seat" listen`. Agree on the scope: answer questions without editing; for explicit edit requests verify the selected text and edit only the named file. Running the listener in an ordinary terminal prints events, but doesn’t turn them into agent work by itself.
2. Select that same executable under **Custom Script…**. Select a passage and send a comment. The listener prints a JSON event with an `id` and `request` for the standing session. It uses a private Unix socket, not a network service.
3. The session returns its answer or edit summary on stdin to `"/absolute/path/to/standing-seat" reply REQUEST_ID`. For a manual smoke test: `printf '%s\n' 'Received the passage; no edit made.' | /absolute/path/to/standing-seat reply REQUEST_ID`. The bubble shows that exact text.

Stop the listener to disconnect. If it’s offline, nothing is sent. If it accepts the request but doesn’t reply within 150 seconds, emdi reports that instead of sending it twice. The example is a live handoff, not a durable mailbox; re-arm it if your session monitor expires. For a service that already handles routing and receipts, supply your own executable instead.

## Still a Markdown viewer

![A fictional field guide rendered without comment controls](docs/screenshots/viewer.png)

Native Swift and AppKit, with GitHub-flavored Markdown rendered by cmark-gfm in a WKWebView. Tables, task lists, footnotes, syntax-highlighted code, light and dark mode, find (⌘F), zoom, tabs and print/PDF. Files live-reload when edited elsewhere. Finder Quick Look works without an agent; scripts in Markdown never run.

```sh
make app        # build/emdi.app, locally signed
make install    # install in /Applications and register Quick Look
make default    # also make emdi the default .md viewer
make run FILE=notes.md
swift test
```

## Test the interaction

After `make app`, run `python3 scripts/gui/acceptance.py` from a macOS terminal with Accessibility, Screen Recording and System Events automation enabled. It opens a disposable copy of [Signal atlas](docs/Signal%20atlas.md), selects the middle of three identical table cells, and checks that a delayed edit doesn’t pull you away. It then compares and undoes the edit without losing a later change elsewhere. No model or credentials are needed. Add `--live --claude "$(command -v claude)"` to try the same fixture with a real signed-in Claude Code CLI.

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

## License

[MIT](LICENSE). Bundled third-party code (cmark-gfm, highlight.js) is listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
