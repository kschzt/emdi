import Foundation
import XCTest
@testable import EmdiCore

final class PassageRevisionTests: XCTestCase {
    func testDuplicateTableCellsUseMappedRangeNotFirstMatch() throws {
        let old = "# 👋\r\n\r\n| X | Y |\r\n|---|---|\r\n| same | same |\r\n"
        let new = old.replacingOccurrences(of: "same |\r\n", with: "revised |\r\n")
        let selection = try XCTUnwrap(MarkdownSelection.map(in: old, sourcepos: "5:9-5:14", selectedText: "same"))
        let revision = try XCTUnwrap(PassageRevision.external(snapshot: old, current: new, selectedText: "same", range: selection.range))
        XCTAssertEqual(revision.before, "same")
        XCTAssertEqual(revision.after, "revised")
        XCTAssertNil(PassageRevision.external(snapshot: old, current: new, selectedText: "same", range: nil))
        XCTAssertNil(PassageRevision.external(snapshot: old, current: new, selectedText: "same", range: (old as NSString).range(of: "same")))
        XCTAssertEqual(revision.inverse(in: "intro\n" + new)?.revised, "intro\n" + old)
        XCTAssertNil(revision.inverse(in: new.replacingOccurrences(of: "revised", with: "elsewhere")))
    }

    func testUndoAndRedoPreserveUnrelatedLaterChanges() throws {
        let original = "header\nfoo bar\nfooter"
        let revision = try XCTUnwrap(PassageRevision(snapshot: original, range: (original as NSString).range(of: "foo"), replacement: "new"))
        for (current, expected) in [("other header\nnew bar\nfooter", "other header\nfoo bar\nfooter"),
                                    ("header\nnew bar\nother footer", "header\nfoo bar\nother footer")] {
            let undo = try XCTUnwrap(revision.inverse(in: current))
            XCTAssertEqual(undo.revised, expected)
            XCTAssertEqual(undo.inverse(in: expected)?.revised, current)
        }
        XCTAssertNil(revision.inverse(in: "header\nnew BAR\nfooter"))
        XCTAssertNil(revision.inverse(in: "header\nnew bar\nnew bar\nfooter"))
    }

    func testExternalRequiresOneLocalChange() throws {
        let old = "header\nold words here\nfooter"
        func capture(_ current: String, _ selected: String = "old words here") -> PassageRevision? {
            PassageRevision.external(snapshot: old, current: current, selectedText: selected, range: nil)
        }
        XCTAssertEqual(capture("header\nupdated\nfooter")?.after, "updated")
        XCTAssertNil(capture("other\nupdated\nfooter"))
        XCTAssertNil(capture("header\nOLD words HERE\nfooter"))
        XCTAssertNil(capture("header\nold words here appended\nfooter"))
        XCTAssertNil(capture("header\nnew\nparagraph\nfooter"))
        XCTAssertNil(capture(old))
        XCTAssertNil(PassageRevision.external(snapshot: "xx", current: "x", selectedText: "x", range: NSRange(location: 1, length: 1)))
    }

    func testLiteralGuardsAndEmptyReplacement() throws {
        let old = "a café!"
        let r = (old as NSString).range(of: "café")
        let deleted = try XCTUnwrap(PassageRevision.external(snapshot: old, current: "a !", selectedText: "café", range: r))
        XCTAssertEqual(deleted.inverse(in: "a !")?.revised, old)
        XCTAssertNil(deleted.inverse(in: "a  !"))
        XCTAssertNil(PassageRevision.external(snapshot: old, current: "a x!", selectedText: "cafe\u{301}", range: r))
        XCTAssertNil(PassageRevision.external(snapshot: old, current: "a x!", selectedText: "café", range: NSRange(location: NSNotFound, length: 1)))
    }
}
