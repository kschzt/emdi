import AppKit

/// A transient receipt, with a passage-sized comparison on demand. Text is plain and selectable.
final class ReplyPanel: NSViewController {
    private let width: CGFloat, maxHeight: CGFloat
    private let heading: String, message: String
    private let before: String?, after: String?, draft: String?
    private let comparing: Bool
    var onUndo: (() -> Void)?
    var onRetry: (() -> Void)?
    var onCompare: (() -> Void)?

    init(width: CGFloat, maxHeight: CGFloat, title: String, message: String, comparing: Bool, before: String?, after: String?, draft: String?) {
        self.width = width; self.maxHeight = maxHeight
        self.heading = title; self.message = message; self.comparing = comparing
        self.before = before; self.after = after; self.draft = draft
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() { view = NSView(); render() }

    private func render() {
        let content = NSMutableAttributedString()
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 3; paragraph.paragraphSpacing = 5
        func append(_ value: String, label: Bool = false) {
            content.append(NSAttributedString(string: value, attributes: [
                .font: label ? NSFont.systemFont(ofSize: 12, weight: .semibold) : NSFont.systemFont(ofSize: 15),
                .foregroundColor: label ? NSColor.secondaryLabelColor : NSColor.labelColor,
                .paragraphStyle: paragraph
            ]))
        }
        append(heading + "\n", label: true); append(message)
        if comparing, let before, let after {
            append("\n\nBefore\n", label: true); append(before.isEmpty ? "(empty)" : before)
            append("\n\nAfter\n", label: true); append(after.isEmpty ? "(removed)" : after)
        }
        if let draft { append("\n\nYour comment\n", label: true); append(draft) }
        let body = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 1))
        body.isEditable = false; body.drawsBackground = false
        body.isVerticallyResizable = true
        body.textContainer?.containerSize = NSSize(width: width - 28, height: .greatestFiniteMagnitude)
        body.textContainerInset = NSSize(width: 14, height: 12)
        body.textStorage?.setAttributedString(content)
        guard let layout = body.layoutManager, let container = body.textContainer else { return }
        layout.ensureLayout(for: container)
        let fullHeight = ceil(layout.usedRect(for: container).height) + 2 * body.textContainerInset.height
        body.frame.size.height = fullHeight

        var actions: [NSButton] = []
        func action(_ title: String, _ selector: Selector) { actions.append(NSButton(title: title, target: self, action: selector)) }
        if before != nil { action(comparing ? "Hide comparison" : "Compare", #selector(compare)) }
        if onUndo != nil { action("Undo this edit", #selector(undoEdit)) }
        if draft != nil { action("Copy comment", #selector(copyDraft)) }
        if onRetry != nil { action("Edit and retry…", #selector(retry)) }
        let footer: CGFloat = actions.isEmpty ? 0 : 44
        let visibleHeight = min(fullHeight, maxHeight - footer)
        view.subviews.forEach { $0.removeFromSuperview() }
        let size = NSSize(width: width, height: visibleHeight + footer)
        view.frame.size = size
        let scroll = NSScrollView(frame: NSRect(x: 0, y: footer, width: width, height: visibleHeight))
        scroll.drawsBackground = false; scroll.scrollerStyle = .overlay
        scroll.hasVerticalScroller = fullHeight > visibleHeight
        scroll.documentView = body; view.addSubview(scroll)
        body.scrollRangeToVisible(NSRange(location: 0, length: 0))
        var x: CGFloat = 14
        for button in actions {
            button.sizeToFit(); button.frame.origin = NSPoint(x: x, y: 10)
            view.addSubview(button); x += button.frame.width + 4
        }
        preferredContentSize = size
    }
    @objc private func compare() { onCompare?() }
    @objc private func undoEdit() { onUndo?() }
    @objc private func retry() { onRetry?() }
    @objc private func copyDraft() {
        guard let draft else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(draft, forType: .string)
    }
}
