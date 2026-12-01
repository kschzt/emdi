import Foundation
import cmark_gfm
import cmark_gfm_extensions

public enum Markdown {
    private static let registered: Void = cmark_gfm_core_extensions_ensure_registered()
    private static let extensions = ["table", "strikethrough", "autolink", "tagfilter", "tasklist"]

    /// Markdown → HTML fragment (GitHub-flavored).
    public static func html(_ source: String) -> String {
        _ = registered
        let md = stripFrontMatter(source)
        let opts = CMARK_OPT_SMART | CMARK_OPT_UNSAFE | CMARK_OPT_FOOTNOTES

        guard let parser = cmark_parser_new(opts) else { return "" }
        defer { cmark_parser_free(parser) }
        for name in extensions {
            if let ext = cmark_find_syntax_extension(name) {
                cmark_parser_attach_syntax_extension(parser, ext)
            }
        }
        cmark_parser_feed(parser, md, md.utf8.count)
        guard let doc = cmark_parser_finish(parser) else { return "" }
        defer { cmark_node_free(doc) }
        guard let out = cmark_render_html(doc, opts, cmark_parser_get_syntax_extensions(parser)) else { return "" }
        defer { free(out) }
        return String(cString: out)
    }

    /// Drop a leading YAML front-matter block instead of rendering it as a <hr> + paragraph.
    private static func stripFrontMatter(_ s: String) -> String {
        guard s.hasPrefix("---\n") || s.hasPrefix("---\r\n") else { return s }
        let lines = s.split(separator: "\n", omittingEmptySubsequences: false)
        for i in 1..<lines.count where lines[i].trimmingCharacters(in: .whitespaces) == "---" {
            return lines[(i + 1)...].joined(separator: "\n")
        }
        return s
    }
}
