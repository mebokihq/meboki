import Foundation

/// A field's value with some runs taken out: the inverse of `BlockBreaks`.
///
/// Google Docs' hidden copy (braille support on) holds each list label as text ("1. ", "a)", "• "; probed
/// 2026-12-28), though the document has no such characters. A small model drops them, and a fix written over one
/// deletes the list formatting. The check sees `text`, without the runs; ranges map both ways. All offsets are
/// UTF-16. With no runs, `text` is `real` and both maps are the identity.
public struct HiddenRuns: Equatable, Sendable {
    /// The field's real value.
    public let real: String
    /// The ranges of `real` taken out: sorted, not empty, not overlapping.
    public let runs: [NSRange]
    /// `real` without the runs.
    public let text: String

    private let realLength: Int
    private let textLength: Int

    public init(real: String, runs: [NSRange]) {
        let ns = real as NSString
        var clean: [NSRange] = []
        for r in runs.sorted(by: { $0.location < $1.location })
        where r.length > 0 && r.location >= (clean.last.map(NSMaxRange) ?? 0) && NSMaxRange(r) <= ns.length {
            clean.append(r)
        }
        self.real = real
        self.runs = clean
        realLength = ns.length
        textLength = ns.length - clean.reduce(0) { $0 + $1.length }
        if clean.isEmpty {
            text = real
        } else {
            let out = NSMutableString(string: real)
            for r in clean.reversed() { out.deleteCharacters(in: r) }
            text = out as String
        }
    }

    /// `text` offset → `real` offset. Where a run was taken out, the offset after it: the start of a list item's
    /// text, never before its label.
    private func realOffset(_ t: Int) -> Int {
        var at = t
        for r in runs {
            guard r.location <= at else { break }
            at += r.length
        }
        return at
    }

    /// `real` offset → `text` offset. An offset inside a run maps to where the run was taken out.
    private func textOffset(_ r: Int) -> Int {
        var hidden = 0
        for run in runs {
            guard run.location < r else { break }
            hidden += min(NSMaxRange(run), r) - run.location
        }
        return r - hidden
    }

    /// `range` of `text` in `real`: from its first character to its last, so a run between them is inside (see
    /// `writable`), and one right before or after isn't. Nil outside the text.
    public func toReal(_ range: NSRange) -> NSRange? {
        guard range.location >= 0, range.length >= 0, NSMaxRange(range) <= textLength else { return nil }
        let start = realOffset(range.location)
        guard range.length > 0 else { return NSRange(location: start, length: 0) }
        return NSRange(location: start, length: realOffset(NSMaxRange(range) - 1) + 1 - start)
    }

    /// `range` of `real` in `text`; run characters in it are dropped. Nil outside the value.
    public func toText(_ range: NSRange) -> NSRange? {
        guard range.location >= 0, range.length >= 0, NSMaxRange(range) <= realLength else { return nil }
        let start = textOffset(range.location)
        return NSRange(location: start, length: textOffset(NSMaxRange(range)) - start)
    }

    /// Replacing `range` of `text` leaves every run alone: none lies inside it in `real`.
    public func writable(_ range: NSRange) -> Bool {
        guard let r = toReal(range) else { return false }
        return !runs.contains { NSIntersectionRange($0, r).length > 0 }
    }

    /// `range` of `real` without the run it starts with (a list item's paragraph without its label).
    public func content(of range: NSRange) -> NSRange {
        guard let run = runs.first(where: { $0.location == range.location }), run.length <= range.length else { return range }
        return NSRange(location: NSMaxRange(run), length: range.length - run.length)
    }

    // MARK: Lining the copy's elements up with its value

    /// A text leaf of the copy: a list label, or any other text.
    public struct Leaf: Equatable, Sendable {
        public var text: String
        public var isLabel: Bool
        public init(_ text: String, isLabel: Bool = false) {
            self.text = text
            self.isLabel = isLabel
        }
    }

    /// Where the labels among `leaves` (document order) sit in `real`. Every leaf must follow the one before with
    /// only line breaks in between, every label must start a line, and only line breaks may be left at the end:
    /// otherwise nil, never a guess.
    public static func labelRanges(leaves: [Leaf], in real: String) -> [NSRange]? {
        guard leaves.contains(where: \.isLabel) else { return [] }
        let ns = real as NSString
        let newline = UInt16(10)
        var at = 0
        var out: [NSRange] = []
        for leaf in leaves {
            if leaf.text.utf16.allSatisfy({ $0 == newline }) { continue }
            while !matches(leaf.text, ns, at) {
                guard at < ns.length, ns.character(at: at) == newline else { return nil }
                at += 1
            }
            let r = NSRange(location: at, length: leaf.text.utf16.count)
            if leaf.isLabel {
                guard at == 0 || ns.character(at: at - 1) == newline else { return nil }
                out.append(r)
            }
            at = NSMaxRange(r)
        }
        while at < ns.length {
            guard ns.character(at: at) == newline else { return nil }
            at += 1
        }
        return out
    }

    /// The range of each paragraph string in `real`. Chrome puts a `\n` between two paragraphs with text that is in
    /// neither one's string, and none next to an empty paragraph, whose string is a lone `\n` (2026-12-28). Nil when
    /// anything else is left over.
    public static func paragraphRanges(_ strings: [String], in real: String) -> [NSRange]? {
        let ns = real as NSString
        var at = 0
        var out: [NSRange] = []
        for s in strings {
            if !matches(s, ns, at) {
                guard at < ns.length, ns.character(at: at) == 10, matches(s, ns, at + 1) else { return nil }
                at += 1
            }
            let r = NSRange(location: at, length: s.utf16.count)
            out.append(r)
            at = NSMaxRange(r)
        }
        return at == ns.length ? out : nil
    }

    private static func matches(_ s: String, _ ns: NSString, _ at: Int) -> Bool {
        let length = s.utf16.count
        return at + length <= ns.length && ns.compare(s, options: .literal, range: NSRange(location: at, length: length)) == .orderedSame
    }
}
