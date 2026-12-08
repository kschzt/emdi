// Standalone macOS DOM test; from the repo root:
// out=$(mktemp -d) && swiftc -swift-version 6 Tests/PassageAnchor/main.swift Sources/emdi/PassageAnchor.swift -o "$out/test" && "$out/test"
import WebKit

enum Template {} // Compile the actual extension without importing the executable target.

@MainActor
final class Harness: NSObject, WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let tests = #"""
        const article = document.getElementById('content');
        const set = html => { article.innerHTML = html; };
        const assert = (ok, msg) => { if (!ok) throw Error(msg); };
        function select(b, from, to) {
          const r = new Range(); r.setStart(b.firstChild,from); r.setEnd(b.lastChild,to);
          return emdiCaptureAnchor(r,b);
        }
        function mark(key) { return [...CSS.highlights.get(key)].map(r=>r.toString()).join('|'); }
        const para = '<p>Today we say <i>hello</i> there, reader.</p>';
        set(para);
        const b = article.firstChild, r = new Range();
        r.setStart(b.firstChild,9); r.setEnd(b.querySelector('i').firstChild,5);
        const a = JSON.parse(JSON.stringify(emdiCaptureAnchor(r,b)));
        set('<p style="height:2500px">inserted</p>'+para);
        const y = scrollY;
        let q = emdiLocateAnchor(a,false);
        assert(q.located && !q.changed && !q.visible && scrollY === y,'passive must not scroll');
        q = emdiLocateAnchor(a,true);
        assert(q.visible && scrollY > y && mark('emdi-passage-reveal') === 'say hello','reveal split range');
        set(para.replace('say <i>hello</i>','wave 👋'));
        q = emdiLocateAnchor(a,false);
        assert(q.located && q.changed && q.visible && mark('emdi-passage') === 'wave 👋','contextual rewrite');
        set(para+para);
        assert(!emdiLocateAnchor(a,true).located,'ambiguous after capture');
        set('<p>say hello</p>');
        assert(!emdiLocateAnchor(a,true).located,'stale quote alone');
        const table = '<table><thead><tr><th>Name</th><th>Status</th></tr></thead><tbody><tr><td>A</td><td>Open</td></tr><tr><td>B</td><td>Open</td></tr></tbody></table>';
        set(table);
        const cells = article.querySelectorAll('td');
        const t = select(cells[3],0,4);
        assert(t,'identical cell captured');
        r.setStart(cells[2].firstChild,0); r.setEnd(cells[3].firstChild,4);
        assert(emdiCaptureAnchor(r,cells[2]) === null,'cross-cell selection unsupported');
        set('<p>insert</p>'+table.replace('<td>B</td><td>Open','<td>B</td><td>Done'));
        q = emdiLocateAnchor(t,false);
        assert(q.changed && mark('emdi-passage') === 'Done','revised cell in correct row');
        set(table.replace('<td>B</td>','<td>C</td>'));
        assert(!emdiLocateAnchor(t,true).located,'missing row');
        set('<pre style="width:140px;overflow:auto">'+ 'x'.repeat(65) +' end</pre>');
        const pre = article.firstChild, h = select(pre,66,69);
        assert(!emdiLocateAnchor(h,false).visible && pre.scrollLeft === 0,'clipped text is offscreen');
        assert(emdiLocateAnchor(h,true).visible && pre.scrollLeft > 0,'reveal in horizontal scrollport');
        true;
        """#
        webView.evaluateJavaScript(tests, in: nil, in: .defaultClient) { result in
            switch result {
            case .success: print("PassageAnchor DOM tests passed"); exit(0)
            case .failure(let error): fputs("\(error as NSError)\n", stderr); exit(1)
            }
        }
    }
}

let app = NSApplication.shared
let config = WKWebViewConfiguration()
config.userContentController.addUserScript(WKUserScript(source: Template.anchorScript,
    injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: .defaultClient))
let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
let harness = Harness()
web.navigationDelegate = harness
web.loadHTMLString("<!doctype html><article id='content'></article>", baseURL: nil)
DispatchQueue.main.asyncAfter(deadline: .now()+30) { fputs("WKWebView timed out\n", stderr); exit(1) }
app.run()
