import AppKit

/// The composer stays in native UI, outside the document's (untrusted) HTML.
final class InlineComment: NSViewController {
    let field = NSTextField()
    private let send: (String) -> Void
    let messaging: Bool
    init(messaging: Bool, send: @escaping (String) -> Void) {
        self.messaging = messaging
        self.send = send
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func loadView() {
        field.placeholderString = messaging ? "Ask or comment on this passage…" : "How should this passage change?"
        field.target = self
        field.action = #selector(submit)
        let button = NSButton(title: messaging ? "Send" : "Revise", target: self, action: #selector(submit))
        let stack = NSStackView(views: [field, button])
        stack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        stack.frame.size = NSSize(width: 350, height: 48)
        view = stack
    }
    @objc private func submit() {
        let instruction = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !instruction.isEmpty { send(instruction) }
    }
}

extension Template {
    static let commentScript = #"""
    let commentEnabled = false, messagingMode = false, clickedSelection = null;
    const commentButton = document.createElement('button');
    commentButton.textContent = 'Comment…';
    Object.assign(commentButton.style, {position:'fixed', zIndex:2147483647, display:'none',
      padding:'3px 8px', borderRadius:'6px', font:'menu', cursor:'pointer'});
    document.body.append(commentButton);
    function commentSelection(capture = true) {
      const s = getSelection();
      if (!s.rangeCount || s.isCollapsed) return null;
      const r = s.getRangeAt(0), el = n => n.nodeType === 1 ? n : n.parentElement;
      const article = document.getElementById('content');
      if (!article.contains(r.commonAncestorContainer)) return null;
      const block = el(r.startContainer).closest('[data-sourcepos]');
      if (!messagingMode && (!block || block !== el(r.endContainer).closest('[data-sourcepos]'))) return null;
      const rects = Array.from(r.getClientRects());
      const rect = rects.find(q => q.height && q.bottom > 0 && q.top < innerHeight) || r.getBoundingClientRect();
      if (!capture) return {x:rect.left, y:rect.top};
      return {passage:emdiCaptureAnchor(r, block), text:r.toString(), pos:block?.dataset.sourcepos || "", context:block?.innerText?.slice(0,8000) || "", x:rect.left, y:rect.top,
              revision:document.getElementById('content').dataset.revision || '0'};
    }
    function positionComment() {
      const s = commentEnabled && commentSelection(false);
      commentButton.style.display = s && s.y >= 0 && s.y <= innerHeight ? 'block' : 'none';
      if (s) { commentButton.style.left = Math.max(0, Math.min(innerWidth-90,s.x))+'px';
               commentButton.style.top = Math.max(3,Math.min(innerHeight-commentButton.offsetHeight-3,s.y-commentButton.offsetHeight-3))+'px'; }
    }
    document.addEventListener('selectionchange', positionComment);
    window.addEventListener('scroll', positionComment);
    commentButton.addEventListener('mousedown', e => { clickedSelection = commentSelection(); e.preventDefault(); });
    commentButton.addEventListener('click', e => {
      if (e.isTrusted && commentEnabled) webkit.messageHandlers.comment.postMessage(clickedSelection || commentSelection());
    });
    function highlightRevision(start) {
      const b = [...document.querySelectorAll('#content [data-sourcepos]')]
        .find(el => el.dataset.sourcepos.split('-')[0] === start && !el.querySelector('[data-sourcepos]'));
      b?.animate([{backgroundColor:'rgba(220,175,45,.28)'},{backgroundColor:'transparent'}], 3200);
    }
    """#
}
