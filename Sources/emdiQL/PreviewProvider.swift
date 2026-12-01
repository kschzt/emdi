import Foundation
import QuickLookUI
import UniformTypeIdentifiers
import EmdiCore

/// Spacebar preview in Finder. Data-based: we hand Quick Look a finished HTML page.
/// No JS runs here, so code is highlighted up front, and local images are passed
/// along as attachments (the preview can't load file:// URLs itself).
@objc(PreviewProvider)
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    private static let renderer = Renderer(bundle: Bundle(for: PreviewProvider.self))
    private static let css = renderer.css + "body { padding: 28px 32px 64px; }"
    private static let imgSrc = try! NSRegularExpression(
        pattern: #"(<img\b[^>]*?\bsrc=)(["'])([^"']*)\2"#, options: .caseInsensitive)
    private static let maxImageBytes = 20 << 20

    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let data = try Data(contentsOf: request.fileURL)
        var body = Self.renderer.fragment(String(decoding: data, as: UTF8.self))
        let attachments = Self.inlineLocalImages(&body, base: request.fileURL.deletingLastPathComponent())
        let html = Page.html(body: body, base: nil, css: Self.css)

        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 860, height: 1000)) { _ in
            Data(html.utf8)
        }
        reply.attachments = attachments
        return reply
    }

    /// Rewrites <img src="relative/or/file-url"> to cid: references with the image data attached.
    private static func inlineLocalImages(_ html: inout String, base: URL) -> [String: QLPreviewReplyAttachment] {
        var attachments: [String: QLPreviewReplyAttachment] = [:]
        let ns = html as NSString
        var out = ""
        var last = 0
        for m in imgSrc.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let src = ns.substring(with: m.range(at: 3)).replacingOccurrences(of: "&amp;", with: "&")
            guard let url = URL(string: src, relativeTo: base)?.absoluteURL, url.isFileURL,
                  let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maxImageBytes,
                  let bytes = try? Data(contentsOf: url) else { continue }
            let id = "img\(attachments.count)"
            let type = UTType(filenameExtension: url.pathExtension) ?? .image
            attachments[id] = QLPreviewReplyAttachment(data: bytes, contentType: type)
            let r = m.range(at: 3)
            out += ns.substring(with: NSRange(location: last, length: r.location - last)) + "cid:\(id)"
            last = r.location + r.length
        }
        guard !attachments.isEmpty else { return [:] }
        html = out + ns.substring(from: last)
        return attachments
    }
}
