import Foundation
import JavaScriptCore

/// Syntax-highlights fenced code blocks in rendered HTML by running highlight.js in
/// JavaScriptCore, so the result is plain HTML + CSS classes. That works in Quick Look,
/// where no JavaScript runs, and keeps the app's page free of a highlighting script.
public final class Highlighter {
    private let highlight: JSValue
    private let lock = NSLock()  // JSContext isn't safe to use from several threads at once

    public init?(highlightJS: String) {
        guard !highlightJS.isEmpty, let ctx = JSContext() else { return nil }
        ctx.evaluateScript(highlightJS)
        ctx.evaluateScript(Self.glue)
        guard let fn = ctx.objectForKeyedSubscript("emdiHighlightHTML"), !fn.isUndefined,
              ctx.exception == nil else { return nil }
        highlight = fn
    }

    public func callAsFunction(_ html: String) -> String {
        guard html.contains("<code class=\"language-") else { return html }
        lock.lock(); defer { lock.unlock() }
        return highlight.call(withArguments: [html])?.toString() ?? html
    }

    // cmark-gfm emits <pre><code class="language-x">…escaped text…</code></pre>.
    private static let glue = #"""
    function emdiHighlightHTML(html) {
      return html.replace(/(<pre(?: data-sourcepos="[0-9:-]+")?>)<code class="language-([^"\s]+)">([\s\S]*?)<\/code><\/pre>/g,
        function (whole, pre, lang, code) {
          if (!hljs.getLanguage(lang)) return whole;
          var text = code.replace(/&lt;/g, '<').replace(/&gt;/g, '>')
                         .replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&amp;/g, '&');
          try {
            var out = hljs.highlight(text, { language: lang, ignoreIllegals: true }).value;
            return pre + '<code class="hljs language-' + lang + '">' + out + '</code></pre>';
          } catch (e) { return whole; }
        });
    }
    """#
}

/// Markdown → highlighted HTML fragment, with resources from the given bundle.
public final class Renderer {
    private let highlighter: Highlighter?
    public let css: String

    public init(bundle: Bundle = .main) {
        css = Page.resource("style", "css", in: bundle)
        highlighter = Highlighter(highlightJS: Page.resource("highlight.min", "js", in: bundle))
    }

    public func fragment(_ markdown: String, sourcePositions: Bool = false) -> String {
        let html = Markdown.html(markdown, sourcePositions: sourcePositions)
        return highlighter?(html) ?? html
    }
}
