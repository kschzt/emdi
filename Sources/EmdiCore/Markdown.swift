import Foundation
import cmark_gfm
import cmark_gfm_extensions

public enum Markdown {
    private static let registered: Void = cmark_gfm_core_extensions_ensure_registered()
    private static let extensions = ["table", "strikethrough", "autolink", "tagfilter", "tasklist"]

    /// Markdown → HTML fragment (GitHub-flavored). Quick Look doesn't need source positions.
    public static func html(_ source: String, sourcePositions: Bool = false) -> String {
        withDocument(body(of: source), sourcePositions: sourcePositions) { doc, parser, opts in
            guard let out = cmark_render_html(doc, opts, cmark_parser_get_syntax_extensions(parser)) else { return "" }
            defer { free(out) }
            return String(cString: out)
        } ?? ""
    }

    static func withDocument<T>(_ body: Substring, sourcePositions: Bool,
                                _ visit: (UnsafeMutablePointer<cmark_node>, UnsafeMutablePointer<cmark_parser>, Int32) -> T?) -> T? {
        _ = registered
        let opts = CMARK_OPT_SMART | CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES | (sourcePositions ? CMARK_OPT_SOURCEPOS : 0)
        guard let parser = cmark_parser_new(opts) else { return nil }
        defer { cmark_parser_free(parser) }
        for name in extensions {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }
        cmark_parser_feed(parser, String(body), body.utf8.count)
        guard let doc = cmark_parser_finish(parser) else { return nil }
        defer { cmark_node_free(doc) }
        return visit(doc, parser, opts)
    }

    /// Keep a slice of the original string so positions can be translated back without
    /// normalizing line endings or reconstructing the skipped YAML.
    static func body(of source: String) -> Substring {
        let whole = source[...]
        guard source.hasPrefix("---\n") || source.hasPrefix("---\r\n") else { return whole }
        var line = whole.dropFirst(4) // CRLF is one Swift Character.
        while !line.isEmpty {
            let end = line.firstIndex { $0 == "\n" || $0 == "\r\n" } ?? line.endIndex
            let rest = end == line.endIndex ? line[end...] : line[line.index(after: end)...]
            if line[..<end].trimmingCharacters(in: .whitespaces) == "---" { return rest }
            line = rest
        }
        return whole
    }
}
