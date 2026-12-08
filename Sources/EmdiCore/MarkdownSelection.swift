import Foundation
import cmark_gfm

/// A literal selection and its enclosing block, in the unmodified Markdown's UTF-16 coordinates.
public struct MarkdownSelection {
    public let range: NSRange
    public let blockRange: NSRange
    public let blockText: String

    /// Pass the nearest block's `data-sourcepos` from a source-position-enabled fragment of
    /// exactly this snapshot. No document-wide fallback, fuzzy matching or whitespace repair.
    public static func map(in source: String, sourcepos: String, selectedText: String) -> Self? {
        guard !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !selectedText.contains(where: \.isNewline), sourcepos.utf8.count <= 64 else { return nil }
        let body = Markdown.body(of: source)
        return Markdown.withDocument(body, sourcePositions: true) { doc, _, _ in
            guard let it = cmark_iter_new(doc) else { return nil }
            defer { cmark_iter_free(it) }
            var block: UnsafeMutablePointer<cmark_node>?
            var inlines: UnsafeMutablePointer<cmark_node>?
            while cmark_iter_next(it) != CMARK_EVENT_DONE {
                guard cmark_iter_get_event_type(it) == CMARK_EVENT_ENTER,
                      let node = cmark_iter_get_node(it) else { continue }
                let type = cmark_node_get_type(node)
                guard type == CMARK_NODE_PARAGRAPH || type == CMARK_NODE_HEADING || type == CMARK_NODE_ITEM || isCell(node) else { continue }
                guard "\(cmark_node_get_start_line(node)):\(cmark_node_get_start_column(node))-\(cmark_node_get_end_line(node)):\(cmark_node_get_end_column(node))" == sourcepos else { continue }
                var content = node
                if type == CMARK_NODE_ITEM { // Tight lists omit the <p> around their text.
                    guard let paragraph = cmark_node_first_child(node), cmark_node_next(paragraph) == nil,
                          cmark_node_get_type(paragraph) == CMARK_NODE_PARAGRAPH else { continue }
                    content = paragraph
                }
                guard block == nil else { return nil }
                block = node
                inlines = content
            }
            guard let block, let inlines else { return nil }
            let lines = SourceLines(body)
            guard let bounds = lines.range(of: block),
                  !isCell(block) || lines.confirmsCell(block, bounds),
                  let inline = cmark_iter_new(inlines) else { return nil }
            defer { cmark_iter_free(inline) }
            let text = String(source[bounds]), blockRange = NSRange(bounds, in: source)
            guard let match = unique(selectedText, in: text) else { return nil }
            let range = NSRange(location: blockRange.location + match.location, length: match.length)
            guard let selected = Range(range, in: source) else { return nil }

            // A unique raw hit alone could be a URL, markup delimiter, or entity name. Prove
            // it is inside a verbatim visible text node; also rule out a second visible hit
            // made by transformations (entities, emphasis boundaries, collapsed whitespace).
            var visible = "", verified = false
            while cmark_iter_next(inline) != CMARK_EVENT_DONE {
                guard cmark_iter_get_event_type(inline) == CMARK_EVENT_ENTER,
                      let node = cmark_iter_get_node(inline), node != inlines else { continue }
                switch cmark_node_get_type(node) {
                case CMARK_NODE_TEXT, CMARK_NODE_CODE:
                    guard let value = cmark_node_get_literal(node) else { return nil }
                    let literal = String(cString: value)
                    visible += literal
                    if let leaf = lines.range(of: node), leaf.lowerBound <= selected.lowerBound,
                       selected.upperBound <= leaf.upperBound, source[leaf].utf8.elementsEqual(literal.utf8) { verified = true }
                case CMARK_NODE_SOFTBREAK, CMARK_NODE_LINEBREAK: visible += " "
                case CMARK_NODE_EMPH, CMARK_NODE_STRONG, CMARK_NODE_LINK: break
                default: return nil // No assumptions about raw HTML, images, footnotes or extensions.
                }
            }
            let collapse = { (s: String) in s.replacingOccurrences(of: "[ \\t\\n\\r\\f]+", with: " ", options: .regularExpression) }
            guard verified, unique(collapse(selectedText), in: collapse(visible)) != nil else { return nil }
            return Self(range: range, blockRange: blockRange, blockText: text)
        }
    }

    private static func isCell(_ node: UnsafeMutablePointer<cmark_node>) -> Bool {
        cmark_node_get_syntax_extension(node) != nil && String(cString: cmark_node_get_type_string(node)) == "table_cell"
    }

    /// Check overlapping matches too (e.g. "ana" in "banana").
    private static func unique(_ needle: String, in haystack: String) -> NSRange? {
        let text = haystack as NSString
        let first = text.range(of: needle, options: .literal)
        guard first.location != NSNotFound else { return nil }
        let next = first.location + 1
        let rest = NSRange(location: next, length: text.length - next)
        return text.range(of: needle, options: .literal, range: rest).location == NSNotFound ? first : nil
    }
}

/// cmark columns count UTF-8 bytes and the end column is inclusive. Never let a column
/// spill into the next line, split a Unicode character, or mistake CRLF for two newlines.
private struct SourceLines {
    let body: Substring
    var lines: [Range<String.Index>] = []

    init(_ body: Substring) {
        self.body = body
        let bytes = body.utf8
        var start = bytes.startIndex, i = start
        while i < bytes.endIndex {
            let byte = bytes[i]
            if byte == 10 || byte == 13 {
                lines.append(start..<i)
                bytes.formIndex(after: &i)
                if byte == 13, i < bytes.endIndex, bytes[i] == 10 { bytes.formIndex(after: &i) }
                start = i
            } else { bytes.formIndex(after: &i) }
        }
        lines.append(start..<bytes.endIndex)
    }

    /// The table extension bases cell columns on the table's indentation, which may
    /// differ from this row's. Check the physical field at the AST cell's ordinal;
    /// a repeated literal in a neighboring cell isn't proof of the correct location.
    func confirmsCell(_ cell: UnsafeMutablePointer<cmark_node>, _ bounds: Range<String.Index>) -> Bool {
        guard let row = cmark_node_parent(cell), let table = cmark_node_parent(row),
              let parent = cmark_node_parent(table), cmark_node_get_type(parent) == CMARK_NODE_DOCUMENT,
              cmark_node_get_start_line(cell) == cmark_node_get_end_line(cell) else { return false }
        let line = body[lines[Int(cmark_node_get_start_line(cell)) - 1]].utf8
        // Only check rows with unambiguous separators. Leave escaped pipes to cmark.
        guard !line.contains(92), let first = line.firstIndex(where: { $0 != 32 && $0 != 9 }) else { return false }
        var start = line[first] == 124 ? line.index(after: first) : first
        var sibling = cmark_node_first_child(row)
        while let current = sibling {
            let end = line[start...].firstIndex(of: 124) ?? line.endIndex
            if current == cell { return bounds == start..<end }
            guard end != line.endIndex else { return false }
            start = line.index(after: end)
            sibling = cmark_node_next(current)
        }
        return false
    }

    func range(of node: UnsafeMutablePointer<cmark_node>) -> Range<String.Index>? {
        func index(_ line: Int32, _ offset: Int32) -> String.Index? {
            guard line > 0, line <= lines.count, offset >= 0 else { return nil }
            let span = lines[Int(line - 1)]
            guard let i = body.utf8.index(span.lowerBound, offsetBy: Int(offset), limitedBy: span.upperBound) else { return nil }
            return i.samePosition(in: body.base)
        }
        guard let start = index(cmark_node_get_start_line(node), cmark_node_get_start_column(node) - 1),
              let end = index(cmark_node_get_end_line(node), cmark_node_get_end_column(node)), start < end else { return nil }
        return start..<end
    }
}
