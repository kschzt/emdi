import AppKit
import WebKit
import EmdiCore

final class ViewerWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandler {
    private let web: WKWebView
    private let findBar = FindBar()
    private let pageURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("emdi-\(UUID().uuidString).html")
    private var loaded = false

    private var revision = 0
    private var request: Task<Void, Never>?
    private var composer = NSPopover()
    private let resultButton = NSButton(title: "Show reply", target: nil, action: nil)
    private struct CommentResult {
        let id = UUID()
        let passage: [String: Any]?
        let reply: String
        let edit: PassageRevision?
        let failedComment: String?
        let retryInfo: [String: Any]?
    }
    private var latest: CommentResult?

    init() {
        let config = WKWebViewConfiguration()
        // Page scripts are off (untrusted .md may contain raw HTML); our own script runs
        // in an isolated content world, which this setting does not affect.
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.addUserScript(WKUserScript(
            source: [Template.script, Template.anchorScript, Template.commentScript].joined(separator: "\n"), injectionTime: .atDocumentEnd,
            forMainFrameOnly: true, in: .defaultClient))
        web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")  // no white flash in dark mode

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 960),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.backgroundColor = Template.background
        window.minSize = NSSize(width: 360, height: 240)
        window.tabbingMode = .preferred
        let container = NSView()
        web.autoresizingMask = [.width, .height]
        container.addSubview(web)
        findBar.autoresizingMask = [.minXMargin, .minYMargin]
        findBar.isHidden = true
        container.addSubview(findBar)
        window.contentView = container
        web.frame = container.bounds
        super.init(window: window)

        resultButton.target = self
        resultButton.action = #selector(revealResult)
        resultButton.bezelStyle = .rounded
        resultButton.isHidden = true
        resultButton.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(resultButton)
        NSLayoutConstraint.activate([
            resultButton.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -14),
            resultButton.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12)
        ])

        findBar.onSearch = { [weak self] q, step in self?.find(q, step: step) }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

        config.userContentController.add(self, contentWorld: .defaultClient, name: "comment")
        NotificationCenter.default.addObserver(self, selector: #selector(agentChanged), name: .commentAgentChanged, object: nil)
        window.delegate = self
        web.navigationDelegate = self
        shouldCascadeWindows = true
        window.center()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var document: AnyObject? {
        didSet { if document != nil { update() } }
    }

    private var doc: MarkdownDocument? { document as? MarkdownDocument }

    /// First call loads the page; later calls swap the article's HTML in place,
    /// which keeps scroll position and avoids any flash.
    func update(highlight: String = "") {
        guard let doc else { return }
        let body = Template.renderer.fragment(doc.text, sourcePositions: true)
        if !loaded {
            loaded = true
            let base = doc.fileURL?.deletingLastPathComponent()
            let html = Template.page(body: body, base: base)
            try? html.write(to: pageURL, atomically: true, encoding: .utf8)
            web.loadFileURL(pageURL, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        } else {
            let json = String(data: try! JSONEncoder().encode(body), encoding: .utf8)!
            revision += 1
            let start = String(data: try! JSONEncoder().encode(highlight), encoding: .utf8)!
            web.evaluateJavaScript("emdiSet(\(json)); document.getElementById('content').dataset.revision='\(revision)'; highlightRevision(\(start))", in: nil, in: .defaultClient) { [weak self] _ in
                guard let self else { return }
                self.locateResult(reveal: false, present: false)
                guard !self.findBar.isHidden else { return }
                self.find(self.findBar.field.stringValue, step: "'keep'")
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        request?.cancel()
        web.configuration.userContentController.removeScriptMessageHandler(forName: "comment", contentWorld: .defaultClient)
        try? FileManager.default.removeItem(at: pageURL)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { agentChanged() }

    @objc private func agentChanged() {
        composer.close()
        syncCommentButton()
    }

    private func syncCommentButton() {
        let enabled = CommentAgent.selected != .off && request == nil
        web.evaluateJavaScript("commentEnabled=\(enabled); messagingMode=\(CommentAgent.selected == .script); positionComment()", in: nil, in: .defaultClient) { _ in }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        if message.frameInfo.isMainFrame, let info = message.body as? [String: Any] { compose(info) }
    }

    @objc func commentOnSelection(_ sender: Any?) {
        web.evaluateJavaScript("commentSelection()", in: nil, in: .defaultClient) { [weak self] result in
            self?.compose((try? result.get()) as? [String: Any])
        }
    }

    private func compose(_ info: [String: Any]?, draft: String = "") {
        let agent = CommentAgent.selected
        guard agent != .off, request == nil, let doc else { NSSound.beep(); return }
        guard let info, let selected = info["text"] as? String, !selected.isEmpty,
              let pos = info["pos"] as? String, info["revision"] as? String == String(revision) else {
            notice("Select the passage you want to comment on."); return
        }
        let match = MarkdownSelection.map(in: doc.text, sourcepos: pos, selectedText: selected)
        guard agent == .script || match != nil else {
            notice("This selection can’t be safely replaced in the Markdown source. Select a unique phrase in one paragraph."); return
        }
        let snapshot = doc.text
        let zoom = self.web.pageZoom
        let x = (info["x"] as? CGFloat ?? 0) * zoom
        let top = (info["y"] as? CGFloat ?? 0) * zoom
        let y = self.web.isFlipped ? top : self.web.bounds.height - top
        let anchor = NSRect(x:x, y:y, width:1, height:1)
        let editor = InlineComment(messaging: agent == .script) { [weak self] note in
            guard let self, self.request == nil, CommentAgent.selected == agent else { return }
            self.composer.close()
            self.latest = nil
            self.resultButton.isHidden = true
            self.window?.subtitle = agent == .script ? "Waiting for comment reply…" : "Revising selection…"
            self.request = Task { @MainActor in
                defer { self.request = nil; self.window?.subtitle = ""; self.syncCommentButton() }
                var launched = false
                var received = false
                do {
                    guard let path = doc.fileURL?.path else { return }
                    let output = try await agent.run(path: path, selection: selected, context: match?.blockText ?? (info["context"] as? String ?? selected), comment: note) { launched = true }
                    received = true
                    guard !Task.isCancelled, self.doc === doc else { return }
                    guard CommentAgent.selected == agent else {
                        self.finishComment("The agent setting changed while this comment was in flight. Check the document before resending.", info: info, failedComment: note)
                        return
                    }
                    // A script may arrange an edit on disk itself. Its stdout is only a
                    // receipt or answer, never Markdown to splice into the document.
                    if agent == .script {
                        doc.reload(nil) // The receipt can beat the filesystem notification.
                        let edit = PassageRevision.external(snapshot: snapshot, current: doc.text, selectedText: selected, range: match?.range)
                        let message = snapshot != doc.text && edit == nil
                            ? output + "\n\nThe document also changed outside this selection, or the edit could not be isolated. Passage undo isn’t available." : output
                        self.finishComment(message, info: info, edit: edit)
                        return
                    }
                    guard let match else { return }
                    struct Revision: Decodable { let replacement: String; let summary: String }
                    guard let edit = try? JSONDecoder().decode(Revision.self, from: Data(output.utf8)),
                          !edit.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        self.finishComment("The agent replied without a usable revision. Nothing was written.", info: info, failedComment: note); return
                    }
                    let next = (snapshot as NSString).replacingCharacters(in: match.range, with: edit.replacement)
                    let applied = next == snapshot ? nil : try doc.replacePassage(expected: snapshot, range: match.range, with: edit.replacement, highlight: String(pos.prefix { $0 != "-" }))
                    self.finishComment(edit.summary, info: info, edit: applied)
                } catch {
                    guard !Task.isCancelled else { return }
                    let notSent = !launched || error is CommentNotSent
                    let status = notSent ? "Not sent." : received ? "Revision not applied." : "Delivery unconfirmed. Check before resending."
                    self.finishComment(status + "\n\n" + error.localizedDescription, info: info,
                                       failedComment: note, retryInfo: notSent ? info : nil)
                }
            }
            self.agentChanged()
        }
        self.composer.behavior = .transient
        self.composer.contentViewController = editor
        self.composer.show(relativeTo: anchor, of:self.web, preferredEdge:.minY)
        editor.field.stringValue = draft
        editor.view.window?.makeFirstResponder(editor.field)
    }

    private func finishComment(_ reply: String, info: [String: Any], edit: PassageRevision? = nil, failedComment: String? = nil, retryInfo: [String: Any]? = nil) {
        latest = CommentResult(passage: info["passage"] as? [String: Any], reply: reply, edit: edit, failedComment: failedComment, retryInfo: retryInfo)
        resultButton.isHidden = false
        locateResult(reveal: false, present: true)
    }

    @objc private func revealResult() { locateResult(reveal: true, present: true) }

    /// Compute fresh coordinates in the *current* DOM. Only an explicit click may scroll.
    private func locateResult(reveal: Bool, present: Bool) {
        guard let result = latest else { return }
        web.callAsyncJavaScript("return emdiLocateAnchor(anchor, reveal)",
                                arguments: ["anchor": (result.passage as Any?) ?? NSNull(), "reveal": reveal],
                                in: nil, in: .defaultClient) { [weak self] response in
            guard let self, self.latest?.id == result.id else { return }
            let location = (try? response.get()) as? [String: Any]
            let found = location?["located"] as? Bool == true
            self.resultButton.title = result.failedComment != nil ? "Review comment" : (result.edit != nil || (found && location?["changed"] as? Bool == true)) ? "Show change" : "Show reply"
            if present, found, self.window?.isKeyWindow == true, location?["visible"] as? Bool == true,
               let x = location?["x"] as? CGFloat, let top = location?["y"] as? CGFloat {
                let zoom = self.web.pageZoom
                let y = self.web.isFlipped ? top * zoom : self.web.bounds.height - top * zoom
                self.showReply(result, at: NSRect(x:x * zoom, y:y, width:1, height:1))
            } else if reveal {
                let anchor = self.web.convert(self.resultButton.bounds, from: self.resultButton)
                self.showReply(result, at: anchor, unlocated: true)
            }
        }
    }

    private func showReply(_ result: CommentResult, at anchor: NSRect, unlocated: Bool = false, comparing: Bool = false) {
        let panel = ReplyPanel(width: min(600, max(260, web.bounds.width - 56)),
                               maxHeight: min(500, max(120, web.bounds.height * 0.62)),
                               title: result.failedComment != nil ? "Comment saved" : result.edit != nil ? "Passage revised" : "Reply",
                               message: (unlocated ? "Passage no longer located.\n\n" : "") + result.reply,
                               comparing: comparing, before: result.edit?.before, after: result.edit?.after, draft: result.failedComment)
        panel.onUndo = result.edit.map { edit in
            { [weak self] in
                guard let self, let doc = self.doc else { return }
                self.composer.close()
                do {
                    try doc.undoPassage(edit)
                    self.latest = nil
                    self.resultButton.isHidden = true
                } catch { self.notice(error.localizedDescription) }
            }
        }
        if let info = result.retryInfo, let note = result.failedComment, info["revision"] as? String == String(revision) {
            panel.onRetry = { [weak self] in self?.composer.close(); self?.compose(info, draft: note) }
        }
        panel.onCompare = { [weak self] in
            guard let self else { return }
            self.composer.close()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.latest?.id == result.id else { return }
                self.showReply(result, at: anchor, unlocated: unlocated, comparing: !comparing)
            }
        }
        composer.close()
        composer = NSPopover()
        composer.contentViewController = panel
        composer.contentSize = panel.view.frame.size
        composer.behavior = .transient
        composer.show(relativeTo: anchor, of: web, preferredEdge: .minY)
    }

    private func notice(_ message: String) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = "Inline comment"
        alert.informativeText = message
        alert.beginSheetModal(for: window)
    }

    // MARK: - Find

    @objc func showFindBar(_ sender: Any?) {
        guard let window, let content = window.contentView else { return }
        if findBar.isHidden {
            findBar.setFrameOrigin(NSPoint(x: content.bounds.maxX - findBar.frame.width - 14,
                                           y: content.bounds.maxY - findBar.frame.height - 8))
            findBar.isHidden = false
        }
        window.makeFirstResponder(findBar.field)
        findBar.field.selectText(nil)
        if !findBar.field.stringValue.isEmpty { find(findBar.field.stringValue, step: 0) }
    }

    @objc func findNextMatch(_ sender: Any?) { stepFind(1) }
    @objc func findPreviousMatch(_ sender: Any?) { stepFind(-1) }

    private func stepFind(_ step: Int) {
        if findBar.isHidden { showFindBar(nil) }
        find(findBar.field.stringValue, step: step)
    }

    private func find(_ query: String, step: Int) { find(query, step: String(step)) }

    private func find(_ query: String, step: String) {
        let q = String(data: try! JSONEncoder().encode(query), encoding: .utf8)!
        web.evaluateJavaScript("emdiFind(\(q), \(step))", in: nil, in: .defaultClient) { [weak self] result in
            let pair = (try? result.get()) as? [Int]
            self?.findBar.show(count: pair.map { ($0[0], $0[1]) })
        }
    }

    private func hideFindBar() {
        findBar.isHidden = true
        web.evaluateJavaScript("emdiFindClear()", in: nil, in: .defaultClient) { _ in }
        window?.makeFirstResponder(web)
    }

    override func cancelOperation(_ sender: Any?) {
        if !findBar.isHidden { hideFindBar() }
    }

    // MARK: - View menu

    @objc func zoomIn(_ sender: Any?) { web.pageZoom = min(web.pageZoom * 1.1, 3) }
    @objc func zoomOut(_ sender: Any?) { web.pageZoom = max(web.pageZoom / 1.1, 0.5) }
    @objc func zoomReset(_ sender: Any?) { web.pageZoom = 1 }

    @objc func printDocument(_ sender: Any?) {
        guard let window else { return }
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        let op = web.printOperation(with: info)
        op.view?.frame = web.bounds
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }

        // Our own page, or an in-page #anchor.
        if url.isFileURL, url.path == pageURL.path {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)

        // Only follow things the user actually clicked (or dropped onto the window).
        if url.isFileURL, ["md", "markdown", "mdown", "mkd", "mkdn"].contains(url.pathExtension.lowercased()) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        } else if action.navigationType == .linkActivated {
            NSWorkspace.shared.open(url)
        }
    }
}
