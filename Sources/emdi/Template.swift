import AppKit
import EmdiCore

enum Template {
    /// Matches the CSS page background so the window never flashes a different color.
    static let background = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.110, green: 0.110, blue: 0.118, alpha: 1)
            : NSColor(srgbRed: 0.996, green: 0.996, blue: 0.992, alpha: 1)
    }

    static let renderer = Renderer()

    static func page(body: String, base: URL?) -> String {
        // Let the document fill the resizable window; Quick Look keeps its reading width.
        Page.html(body: body, base: base, css: renderer.css + ":root { --measure: none; }")
    }

    /// Runs in an isolated content world (page JS is disabled).
    static let script = #"""
    function emdiDecorate() {
      const seen = {};
      for (const h of document.querySelectorAll('#content :is(h1,h2,h3,h4,h5,h6)')) {
        let slug = h.textContent.trim().toLowerCase()
          .replace(/[^\p{L}\p{N}\s-]/gu, '').replace(/\s+/g, '-');
        if (seen[slug] !== undefined) slug += '-' + (++seen[slug]); else seen[slug] = 0;
        h.id = slug;
      }
    }
    function emdiSet(html) {
      const article = document.getElementById('content');
      // When an edit above the viewport changes layout, preserve the paragraph the
      // reader is looking at, not just the old pixel offset. Don't guess between duplicates.
      const selector = 'p,td,th,li,h1,h2,h3,h4,h5,h6,pre';
      let pin = null;
      if (scrollY > 0) {
        for (const y of [16, 48, 96, innerHeight / 3]) {
          const el = document.elementFromPoint(innerWidth / 2, y)?.closest(selector);
          if (el && article.contains(el)) {
            pin = { tag: el.localName, text: el.textContent, top: el.getBoundingClientRect().top };
            break;
          }
        }
      }
      article.innerHTML = html;
      emdiDecorate();
      if (pin) {
        const hits = [...article.querySelectorAll(pin.tag)].filter(el => el.textContent === pin.text);
        if (hits.length === 1) scrollBy(0, hits[0].getBoundingClientRect().top - pin.top);
      }
    }

    // ---- find: all matches via the CSS Custom Highlight API, current one emphasized
    let emdiRanges = [], emdiIndex = -1, emdiQuery = '';
    function emdiCollect(q) {
      emdiRanges = [];
      const needle = q.toLowerCase();
      if (!needle) return;
      const walk = document.createTreeWalker(document.getElementById('content'), NodeFilter.SHOW_TEXT);
      for (let n; (n = walk.nextNode());) {
        const t = n.data.toLowerCase();
        for (let i = t.indexOf(needle); i !== -1; i = t.indexOf(needle, i + needle.length)) {
          const r = new Range(); r.setStart(n, i); r.setEnd(n, i + needle.length);
          emdiRanges.push(r);
        }
      }
    }
    // Persistent Highlight objects, mutated in place: replacing them leaves stale paint in WebKit.
    const emdiAll = new Highlight(), emdiCur = new Highlight();
    CSS.highlights.set('emdi-find', emdiAll);
    CSS.highlights.set('emdi-current', emdiCur);
    function emdiPaint(scroll) {
      emdiAll.clear(); emdiCur.clear();
      for (const r of emdiRanges) emdiAll.add(r);
      const cur = emdiRanges[emdiIndex];
      if (cur) emdiCur.add(cur);
      if (scroll && cur) {
        const r = cur.getBoundingClientRect();
        if (r.top < 60 || r.bottom > innerHeight - 40)
          scrollTo({ top: scrollY + r.top - innerHeight / 3, behavior: 'smooth' });
      }
    }
    // step: 0 = new search (first match below the fold top), 1 = next, -1 = previous,
    // 'keep' = re-run after a live reload without moving. Returns [current, total].
    function emdiFind(q, step) {
      if (step === 0 || step === 'keep' || q !== emdiQuery) {
        const prev = emdiIndex;
        emdiQuery = q; emdiCollect(q);
        if (step === 'keep') emdiIndex = Math.min(Math.max(prev, 0), emdiRanges.length - 1);
        else {
          emdiIndex = emdiRanges.findIndex(r => r.getBoundingClientRect().top >= 50);
          if (emdiIndex < 0) emdiIndex = emdiRanges.length ? 0 : -1;
        }
      } else if (emdiRanges.length) {
        emdiIndex = (emdiIndex + step + emdiRanges.length) % emdiRanges.length;
      }
      emdiPaint(step !== 'keep');
      return [emdiIndex + 1, emdiRanges.length];
    }
    function emdiFindClear() {
      emdiQuery = ''; emdiRanges = []; emdiIndex = -1;
      emdiAll.clear(); emdiCur.clear();
    }

    // <base> points at the file's folder, so resolve #anchors ourselves.
    document.addEventListener('click', e => {
      const a = e.target.closest('a[href^="#"]');
      if (!a) return;
      e.preventDefault();
      const id = decodeURIComponent(a.getAttribute('href').slice(1));
      const el = document.getElementById(id) || document.getElementsByName(id)[0];
      if (el) el.scrollIntoView({ behavior: 'smooth', block: 'start' });
    });
    emdiDecorate();
    """#
}
