import Foundation

/// A reversible replacement in one particular snapshot. Coordinates are UTF-16;
/// comparisons are literal (canonically equivalent Unicode isn't the same file).
public struct PassageRevision {
    public let before: String
    public let after: String
    public let revised: String
    private let afterRange: NSRange

    public init?(snapshot: String, range: NSRange, replacement: String) {
        guard range.location >= 0, range.length >= 0, range.location <= snapshot.utf16.count,
              range.length <= snapshot.utf16.count - range.location,
              let span = Range(range, in: snapshot) else { return nil }
        before = String(snapshot[span])
        guard !before.utf8.elementsEqual(replacement.utf8) else { return nil }
        after = replacement
        revised = snapshot.replacingCharacters(in: span, with: replacement)
        afterRange = NSRange(location: range.location, length: replacement.utf16.count)
        guard Range(afterRange, in: revised) != nil else { return nil }
    }

    /// Attribute only a literal passage with *both* original flanks still intact.
    /// A supplied but invalid range is a disagreement, not permission to search elsewhere.
    public static func external(snapshot: String, current: String, selectedText: String, range: NSRange?) -> Self? {
        let old = snapshot as NSString, new = current as NSString
        guard !selectedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let r = range ?? unique(selectedText, in: old), r.location >= 0, r.location <= old.length,
              r.length >= 0, r.length <= old.length - r.location, let span = Range(r, in: snapshot),
              snapshot[span].utf8.elementsEqual(selectedText.utf8) else { return nil }
        let suffixLength = old.length - NSMaxRange(r)
        guard r.location <= new.length, suffixLength <= new.length - r.location else { return nil }
        let next = NSRange(location: r.location, length: new.length - r.location - suffixLength)
        guard let nextSpan = Range(next, in: current),
              snapshot[..<span.lowerBound].utf8.elementsEqual(current[..<nextSpan.lowerBound].utf8),
              snapshot[span.upperBound...].utf8.elementsEqual(current[nextSpan.upperBound...].utf8) else { return nil }
        let replacement = String(current[nextSpan])
        // A newly inserted neighboring paragraph/cell or appended text need not be
        // a revision of the selection. Don't stretch the passage to absorb it.
        guard !replacement.contains(where: { $0.isNewline || $0 == "|" }),
              !replacement.utf8.starts(with: selectedText.utf8),
              !replacement.utf8.reversed().starts(with: selectedText.utf8.reversed()),
              !Self.hasSeparateWordEdits(selectedText, replacement),
              let revision = Self(snapshot: snapshot, range: r, replacement: replacement) else { return nil }
        // For pure deletions/repeated runs, the very same delta might describe
        // removing a neighboring occurrence instead (e.g. "xx" -> "x").
        guard !ambiguousBoundary(old: old, new: new, original: r, changed: next) else { return nil }
        return revision
    }

    /// Unchanged interior words separating two changes are evidence of multiple
    /// hunks rather than one replacement. Prefer a missed comparison to a guess.
    private static func hasSeparateWordEdits(_ before: String, _ after: String) -> Bool {
        var a = before.split(whereSeparator: \.isWhitespace)[...]
        var b = after.split(whereSeparator: \.isWhitespace)[...]
        while let x = a.first, let y = b.first, x == y { a = a.dropFirst(); b = b.dropFirst() }
        while let x = a.last, let y = b.last, x == y { a = a.dropLast(); b = b.dropLast() }
        return !Set(a).isDisjoint(with: b)
    }

    private static func ambiguousBoundary(old: NSString, new: NSString, original: NSRange, changed: NSRange) -> Bool {
        guard original.length != changed.length else { return false }
        let shorter = min(old.length, new.length)
        var prefix = original.location
        while prefix < shorter && old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
        var suffix = old.length - NSMaxRange(original)
        while suffix < shorter && old.character(at: old.length - suffix - 1) == new.character(at: new.length - suffix - 1) { suffix += 1 }
        return prefix > min(NSMaxRange(original), NSMaxRange(changed)) || shorter - suffix < original.location
    }

    /// Returns the inverse transaction against today's file, suitable for redo too.
    /// On changed files require the entire containing line(s) at a unique location
    /// in both snapshots. Never search for the replacement string by itself.
    public func inverse(in current: String) -> Self? {
        if revised.utf8.elementsEqual(current.utf8) {
            return Self(snapshot: current, range: afterRange, replacement: before)
        }
        let old = revised as NSString, new = current as NSString
        guard old.length > 0, afterRange.length > 0 else { return nil }
        let line = old.lineRange(for: afterRange)
        // Include the leading delimiter to rule out substring matches inside a line.
        let start = max(0, line.location - 1)
        let anchor = NSRange(location: start, length: NSMaxRange(line) - start)
        let literal = old.substring(with: anchor)
        guard !literal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              Self.unique(literal, in: old) == anchor, let hit = Self.unique(literal, in: new),
              start != 0 || hit.location == 0 || CharacterSet.newlines.contains(UnicodeScalar(new.character(at: hit.location - 1)) ?? " "),
              NSMaxRange(anchor) != old.length || literal.last?.isNewline == true || NSMaxRange(hit) == new.length || CharacterSet.newlines.contains(UnicodeScalar(new.character(at: NSMaxRange(hit))) ?? " ") else { return nil }
        // If both sides have changed the unique line might have been moved or
        // copied over the true target. Don't rebase across that ambiguity.
        guard old.substring(to: start).utf8.elementsEqual(new.substring(to: hit.location).utf8) ||
              old.substring(from: NSMaxRange(anchor)).utf8.elementsEqual(new.substring(from: NSMaxRange(hit)).utf8) else { return nil }
        let range = NSRange(location: hit.location + afterRange.location - start, length: afterRange.length)
        return Self(snapshot: current, range: range, replacement: before)
    }

    private static func unique(_ needle: String, in text: NSString) -> NSRange? {
        guard !needle.isEmpty else { return nil }
        let first = text.range(of: needle, options: .literal)
        guard first.location != NSNotFound else { return nil }
        let start = first.location + 1
        return text.range(of: needle, options: .literal, range: NSRange(location: start, length: text.length - start)).location == NSNotFound ? first : nil
    }
}
