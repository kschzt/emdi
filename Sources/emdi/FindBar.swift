import AppKit

/// Small floating find pill: search field + "3 of 12". Enter / ⇧Enter step, Esc closes.
final class FindBar: NSVisualEffectView, NSSearchFieldDelegate {
    let field = NSSearchField()
    private let count = NSTextField(labelWithString: "")
    var onSearch: (_ query: String, _ step: Int) -> Void = { _, _ in }
    var onClose: () -> Void = {}

    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 300, height: 36))
        material = .popover
        blendingMode = .withinWindow
        state = .active
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.borderWidth = 0.5
        layer?.borderColor = NSColor.separatorColor.cgColor

        field.frame = NSRect(x: 6, y: 6, width: 210, height: 24)
        field.placeholderString = "Find"
        field.sendsSearchStringImmediately = true
        field.focusRingType = .none
        field.delegate = self
        field.target = self
        field.action = #selector(changed)

        count.frame = NSRect(x: 220, y: 9, width: 72, height: 17)
        count.alignment = .center
        count.textColor = .secondaryLabelColor
        count.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)

        addSubview(field)
        addSubview(count)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(count result: (Int, Int)?) {
        guard let (cur, total) = result, !field.stringValue.isEmpty else { count.stringValue = ""; return }
        count.stringValue = total == 0 ? "No matches" : "\(cur) of \(total)"
        count.textColor = total == 0 ? .systemRed : .secondaryLabelColor
    }

    @objc private func changed() { onSearch(field.stringValue, 0) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        switch sel {
        case #selector(insertNewline(_:)):
            onSearch(field.stringValue, NSEvent.modifierFlags.contains(.shift) ? -1 : 1); return true
        case #selector(cancelOperation(_:)):
            onClose(); return true
        default:
            return false
        }
    }
}
