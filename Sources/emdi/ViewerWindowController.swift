import AppKit
import WebKit
import EmdiCore

final class ViewerWindowController: NSWindowController, NSWindowDelegate, WKNavigationDelegate {
    private let web: WKWebView
    private let findBar = FindBar()
    private let pageURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("emdi-\(UUID().uuidString).html")
    private var loaded = false

    init() {
        let config = WKWebViewConfiguration()
        // Page scripts are off (untrusted .md may contain raw HTML); our own script runs
        // in an isolated content world, which this setting does not affect.
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.addUserScript(WKUserScript(
            source: Template.script, injectionTime: .atDocumentEnd,
            forMainFrameOnly: true, in: .defaultClient))
        web = WKWebView(frame: .zero, configuration: config)
        web.setValue(false, forKey: "drawsBackground")  // no white flash in dark mode

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 960),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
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

        findBar.onSearch = { [weak self] q, step in self?.find(q, step: step) }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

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
    func update() {
        guard let doc else { return }
        let body = Template.renderer.fragment(doc.text)
        if !loaded {
            loaded = true
            let base = doc.fileURL?.deletingLastPathComponent()
            let html = Template.page(body: body, base: base)
            try? html.write(to: pageURL, atomically: true, encoding: .utf8)
            web.loadFileURL(pageURL, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        } else {
            let json = String(data: try! JSONEncoder().encode(body), encoding: .utf8)!
            web.evaluateJavaScript("emdiSet(\(json))", in: nil, in: .defaultClient) { [weak self] _ in
                guard let self, !self.findBar.isHidden else { return }
                self.find(self.findBar.field.stringValue, step: "'keep'")
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        try? FileManager.default.removeItem(at: pageURL)
    }

    // MARK: - Find

    @objc func showFindBar(_ sender: Any?) {
        guard let window, let content = window.contentView else { return }
        if findBar.isHidden {
            let top = content.bounds.height - window.contentLayoutRect.height  // titlebar height
            findBar.setFrameOrigin(NSPoint(x: content.bounds.width - findBar.frame.width - 14,
                                           y: content.bounds.height - top - findBar.frame.height - 8))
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
