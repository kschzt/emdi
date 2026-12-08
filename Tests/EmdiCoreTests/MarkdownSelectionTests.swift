import Foundation
import XCTest
@testable import EmdiCore

final class MarkdownSelectionTests: XCTestCase {
    func testViewerOptInAndOriginalUTF16Coordinates() throws {
        for eol in ["\n", "\r\n"] {
            let md = ["---", "title: 👋", "---", "# Hi 🙂 **café**", "", "café"].joined(separator: eol)
            let renderer = Renderer()
            let pos = "1:1-1:19"
            XCTAssertFalse(renderer.fragment(md).contains("data-sourcepos"))
            XCTAssertTrue(renderer.fragment(md, sourcePositions: true).contains("<h1 data-sourcepos=\"\(pos)\">"))
            let selection = try XCTUnwrap(MarkdownSelection.map(in: md, sourcepos: pos, selectedText: "café"))
            XCTAssertEqual(selection.range, (md as NSString).range(of: "café"))
            XCTAssertEqual(selection.blockText, "# Hi 🙂 **café**")
            XCTAssertEqual((md as NSString).substring(with: selection.blockRange), selection.blockText)
        }
    }

    func testMultilineBlockAndTightList() throws {
        let md = "same here\r\nnext word\r\n\r\n- same"
        let paragraph = try XCTUnwrap(MarkdownSelection.map(in: md, sourcepos: "1:1-2:9", selectedText: "word"))
        XCTAssertEqual(paragraph.blockText, "same here\r\nnext word")
        let item = try XCTUnwrap(MarkdownSelection.map(in: md, sourcepos: "4:1-4:6", selectedText: "same"))
        XCTAssertEqual(item.range, (md as NSString).range(of: "same", options: .backwards))
    }

    func testRejectsAmbiguousHiddenOrTransformedText() {
        for (md, text) in [("banana", "ana"), ("same **same**", "same"), ("[x](hidden)", "hidden"),
                           ("&copy; ©", "©"), ("a  b and a b", "a b"), ("a**b** and ab", "ab"),
                           ("word <i>html</i>", "word"), ("hello...", "…"), ("foo**bar**", "foobar"),
                           ("foo bar", " "), ("foo bar", "")] {
            XCTAssertNil(MarkdownSelection.map(in: md, sourcepos: "1:1-1:\(md.utf8.count)", selectedText: text), md)
        }
        XCTAssertNil(MarkdownSelection.map(in: "hello", sourcepos: "1:1-1:4", selectedText: "hell"))
        XCTAssertNil(MarkdownSelection.map(in: "```\nhello\n```", sourcepos: "1:1-3:3", selectedText: "hello"))
    }

    func testNearestTableCellSelectsOnlyThatOccurrence() throws {
        let phrase = "follow the pull or merge request"
        let md = "---\r\ntitle: 👋\r\n---\r\n| Action | Copy |\r\n| --- | --- |\r\n| \(phrase) | \(phrase) |"
        let html = Markdown.html(md, sourcePositions: true)
        for (pos, options) in [("3:2-3:35", NSString.CompareOptions.literal), ("3:37-3:70", .backwards)] {
            XCTAssertTrue(html.contains("<td data-sourcepos=\"\(pos)\">\(phrase)</td>"))
            let hit = try XCTUnwrap(MarkdownSelection.map(in: md, sourcepos: pos, selectedText: phrase))
            XCTAssertEqual(hit.range, (md as NSString).range(of: phrase, options: options))
            XCTAssertEqual(hit.blockText, " \(phrase) ")
            XCTAssertEqual(hit.blockRange, NSRange(location: hit.range.location - 1, length: hit.range.length + 2))
        }
        let header = "1:2-1:9"
        XCTAssertTrue(html.contains("<th data-sourcepos=\"\(header)\">Action</th>"))
        XCTAssertNotNil(MarkdownSelection.map(in: md, sourcepos: header, selectedText: "Action"))
        XCTAssertNil(MarkdownSelection.map(in: md, sourcepos: header, selectedText: "Copy"))
        XCTAssertNil(MarkdownSelection.map(in: md, sourcepos: "3:1-3:71", selectedText: phrase)) // tr
    }

    func testRejectsUnverifiedTableCells() {
        for (row, pos, text) in [("|same same|x|", "3:2-3:10", "same"),
                                 ("|[x](hidden)|x|", "3:2-3:12", "hidden"),
                                 ("|&copy;|x|", "3:2-3:7", "©"),
                                 ("|a\\|b|x|", "3:2-3:5", "a|b"),
                                 ("  |x|x|", "3:4-3:4", "x")] {
            let md = "|a|b|\n|-|-|\n" + row
            XCTAssertTrue(Markdown.html(md, sourcePositions: true).contains("<td data-sourcepos=\"\(pos)\">"), row)
            XCTAssertNil(MarkdownSelection.map(in: md, sourcepos: pos, selectedText: text), row)
        }
    }

    func testUnclosedFrontMatterIsNotStripped() {
        XCTAssertTrue(Markdown.html("---\r\nbody", sourcePositions: true).contains("<p data-sourcepos=\"2:1-2:4\">body"))
    }

    func testHighlightedCodeKeepsSourcepos() throws {
        let highlight = try XCTUnwrap(Highlighter(highlightJS: "var hljs = {getLanguage: () => true, highlight: () => ({value:'abc'})}"))
        let html = Markdown.html("```swift\nabc\n```", sourcePositions: true)
        XCTAssertTrue(highlight(html).contains("<pre data-sourcepos=\"1:1-3:3\"><code class=\"hljs language-swift\">abc"))
    }
}
