import Foundation

public enum Page {
    /// Full HTML document around a rendered Markdown fragment.
    public static func html(body: String, base: URL?, css: String, extraHead: String = "") -> String {
        let baseTag = base.map { "<base href=\"\($0.absoluteString)\">" } ?? ""
        return """
        <!doctype html>
        <html><head><meta charset="utf-8">\(baseTag)
        <meta name="color-scheme" content="light dark">
        <style>\(css)</style>\(extraHead)</head>
        <body><article id="content">\(body)</article></body></html>
        """
    }

    /// Reads a bundled text resource (style.css, highlight.min.js) from the given bundle.
    public static func resource(_ name: String, _ ext: String, in bundle: Bundle = .main) -> String {
        guard let url = bundle.url(forResource: name, withExtension: ext),
              let s = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return s
    }
}
