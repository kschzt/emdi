extension Template {
    /// A request carries its own plain-data anchor across renders. No source line or DOM
    /// index is trusted as evidence that a different passage is the one the reader chose.
    static let anchorScript = #"""
    const [emdiCaptureAnchor, emdiLocateAnchor] = (() => {
      const blocks = 'p,h1,h2,h3,h4,h5,h6,li,pre,td,th';
      const content = () => document.getElementById('content');
      const owner = n => (n.nodeType === 1 ? n : n.parentElement)?.closest(blocks);
      const leaf = b => !b.querySelector(blocks);
      const passive = new Highlight(), active = new Highlight();
      CSS.highlights.set('emdi-passage', passive);
      CSS.highlights.set('emdi-passage-reveal', active);
      const style = document.createElement('style');
      style.textContent = '::highlight(emdi-passage){background-color:rgba(224,167,40,.22)}' +
                          '::highlight(emdi-passage-reveal){background-color:rgba(224,167,40,.48)}';
      document.head.append(style);

      // Identify a table cell by its column, headings and the OTHER cells in the row.
      // Neither a row ordinal nor a sourcepos survives insertions ahead of the table.
      function cellKey(b) {
        if (!b.matches('td,th')) return null;
        const row = b.parentElement, table = b.closest('table');
        if (!row?.cells || !table) return null;
        const values = r => Array.from(r.cells, c => c === b ? null : c.textContent);
        return JSON.stringify([b.cellIndex, values(row), Array.from(table.tHead?.rows || [], values)]);
      }

      function resolve(a) {
        if (a?.v !== 1 || !blocks.split(',').includes(a.tag) || !a.quote ||
            ![a.left,a.quote,a.right].every(s => typeof s === 'string')) return null;
        let match = null;
        for (const b of content().querySelectorAll(a.tag)) {
          if (!leaf(b) || cellKey(b) !== a.cell) continue;
          const text = b.textContent;
          if (!text.startsWith(a.left) || !text.endsWith(a.right)) continue;
          const start = a.left.length, end = text.length - a.right.length;
          if (end <= start) continue;
          const changed = text.slice(start,end) !== a.quote;
          // A whole rewritten paragraph, or just punctuation around a different word,
          // doesn't identify a replacement. A cell also has its row and header key.
          if (changed && !(a.cell && a.cellEvidence) &&
              (a.left + a.right).replace(/[^\p{L}\p{N}]/gu,'').length < 8) continue;
          if (match) return null; // Includes exact-vs-replacement ambiguity.
          match = {b,start,end,changed};
        }
        return match;
      }

      function capture(range, block) {
        if (!range || range.collapsed || !content()?.contains(range.commonAncestorContainer)) return null;
        const b = owner(range.startContainer);
        if (!b || b !== owner(range.endContainer) || !leaf(b) ||
            (block && !(block.contains(b) || b.contains(block)))) return null;
        const quote = range.toString(), text = b.textContent;
        if (!quote.trim() || text.length > 65536) return null;
        const prefix = new Range(); prefix.selectNodeContents(b);
        prefix.setEnd(range.startContainer, range.startOffset);
        const left = prefix.toString();
        const cell = cellKey(b);
        const a = {v:1, tag:b.localName, left, quote, right:text.slice(left.length + quote.length), cell,
                   cellEvidence:!!cell && [...b.parentElement.cells].some(c => c !== b && c.textContent.trim())};
        return resolve(a)?.b === b ? a : null;
      }

      function domRange({b,start,end}) {
        const nodes = document.createTreeWalker(b, NodeFilter.SHOW_TEXT);
        const r = new Range();
        let offset = 0;
        for (let n; (n = nodes.nextNode());) {
          const next = offset + n.length;
          if (offset <= start && start < next) r.setStart(n, start-offset);
          if (offset < end && end <= next) { r.setEnd(n,end-offset); return r; }
          offset = next;
        }
        return null;
      }

      function locate(anchor, reveal) {
        const result = {located:false, changed:false, visible:false, x:0, y:0};
        passive.clear(); active.clear();
        const m = resolve(anchor), r = m && domRange(m);
        if (!r) return result;
        result.located = true; result.changed = m.changed;
        const rects = () => Array.from(r.getClientRects()).filter(q => q.width && q.height);
        // Tables and code blocks can have their own horizontal scrollport. A range
        // inside the window but clipped by that scrollport isn't a visible anchor.
        const clips = [];
        for (let el = m.b; el && el !== document.body; el = el.parentElement) {
          const css = getComputedStyle(el);
          if (css.overflowX !== 'visible' || css.overflowY !== 'visible')
            clips.push({el,x:css.overflowX !== 'visible',y:css.overflowY !== 'visible'});
        }
        function visibleBox() {
          let left = 0, top = 0, right = innerWidth, bottom = innerHeight;
          for (const {el,x,y} of clips) {
            const box = el.getBoundingClientRect();
            if (x) { left = Math.max(left,box.left); right = Math.min(right,box.right); }
            if (y) { top = Math.max(top,box.top); bottom = Math.min(bottom,box.bottom); }
          }
          for (const q of rects()) {
            const x = Math.max(left,q.left), y = Math.max(top,q.top);
            if (x < Math.min(right,q.right) && y < Math.min(bottom,q.bottom)) return {x,y};
          }
          return null;
        }
        let q = visibleBox();
        if (reveal && !q && rects().length) {
          for (const {el,x,y} of clips) {
            const box = el.getBoundingClientRect(), first = rects()[0];
            if (x && (first.right <= box.left || first.left >= box.right)) el.scrollLeft += first.left-box.left;
            if (y && (first.bottom <= box.top || first.top >= box.bottom)) el.scrollTop += first.top-box.top;
          }
          const first = rects()[0];
          scrollBy({top:first.top-innerHeight/3,left:first.left-innerWidth/3,behavior:'instant'});
          q = visibleBox();
        }
        if (q) Object.assign(result,q,{visible:true});
        if (reveal || q) (reveal ? active : passive).add(r);
        return result;
      }
      return [capture,locate];
    })();
    """#
}
