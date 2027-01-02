import Foundation

/// Converts offsets in an editable web area's text (Mail compose) to WebKit's text-marker indexes and back.
///
/// WebKit puts the label of a visible list item into the text ("1. ", "• ", "a. ") but doesn't count it in
/// `AXTextMarkerForIndex`, `AXIndexForTextMarker` and `AXBoundsForRange`. After a list with three numbered items every
/// underline sat nine characters too far right, and a fix would have been pasted there (user report 2027-01-01;
/// macOS 27.3). A form checkbox does the same by one character.
///
/// Nothing is guessed from what a label looks like: a typed "1. " counts normally. `prefix(i)` is the length of
/// the text before marker index `i`, as WebKit gives it. The drift, `prefix(i) − i`, only ever grows along the text, so
/// an index is found by bisection, and two known points with the same drift settle everything between them.
/// At the start of a list item the prefix ends before the label; the label shows up from the next index on.
public struct MarkerIndexMap: Sendable {
    public typealias Prefix = (Int) -> Int?

    private struct Point: Sendable {
        let index: Int
        let offset: Int
        var drift: Int { offset - index }
    }

    /// UTF-16 length of the text, and WebKit's index of its end.
    public let length: Int
    public let end: Int
    /// Known points by index; always holds the start and the end.
    private var points: [Point]

    /// Nil when both counts agree: offsets are indexes then.
    public init?(length: Int, end: Int) {
        guard end >= 0, end < length else { return nil }
        self.length = length
        self.end = end
        points = [Point(index: 0, offset: 0), Point(index: end, offset: length)]
    }

    /// The index for text offset `offset`. The first character after a label is the start of its item. Nil inside a
    /// label, or when WebKit doesn't answer.
    public mutating func index(at offset: Int, prefix: Prefix) -> Int? {
        guard let (low, high) = bracket(offset, prefix: prefix) else { return offset == length ? end : nil }
        if low.offset == offset { return low.index }
        let i = offset - high.drift
        if low.drift == high.drift { return i }
        return i == low.index ? i : nil
    }

    /// The indexes of `range`, or nil when an end is inside a label or the range holds one: such a range can't be
    /// selected as the text shows it.
    public mutating func indexes(of range: NSRange, prefix: Prefix) -> NSRange? {
        guard let a = index(at: range.location, prefix: prefix), let b = index(at: NSMaxRange(range), prefix: prefix),
              b - a == range.length else { return nil }
        return NSRange(location: a, length: range.length)
    }

    /// The indexes of what can be measured of `range`: a label has no place of its own, so its item's first character
    /// stands in for it.
    public mutating func measurable(_ range: NSRange, prefix: Prefix) -> NSRange? {
        func nearest(_ offset: Int) -> Int? {
            if let i = index(at: offset, prefix: prefix) { return i }
            return bracket(offset, prefix: prefix)?.low.index
        }
        guard let a = nearest(range.location), let b = nearest(NSMaxRange(range)), b >= a else { return nil }
        return NSRange(location: a, length: max(b - a, min(1, range.length)))
    }

    /// The text offset for `index`. `afterLabel`: at the start of a list item, the offset after its label (where the
    /// caret is) instead of before it.
    public mutating func offset(of index: Int, afterLabel: Bool, prefix: Prefix) -> Int? {
        guard index < end else { return index == end ? length : nil }
        guard index >= 0, let here = prefix(index) else { return nil }
        add(Point(index: index, offset: here))
        guard afterLabel else { return here }
        for next in (index + 1)...min(index + 8, end) {
            guard let o = next == end ? length : prefix(next) else { continue }
            add(Point(index: next, offset: o))
            return o - (next - index)
        }
        return here
    }

    /// UTF-16 length of the label right before `offset`, 0 when a label doesn't end there. By WebKit's count, never by
    /// how the text looks: a table's first cell also sits in front of the second.
    public mutating func labelLength(before offset: Int, prefix: Prefix) -> Int {
        guard let i = index(at: offset, prefix: prefix), let start = self.offset(of: i, afterLabel: false, prefix: prefix),
              self.offset(of: i, afterLabel: true, prefix: prefix) == offset else { return 0 }
        return offset - start
    }

    /// Neighbouring points around `offset`: `low` at or before it, `high` after it, with the same drift or with no
    /// index between them that WebKit answers for.
    private mutating func bracket(_ offset: Int, prefix: Prefix) -> (low: Point, high: Point)? {
        guard offset >= 0, offset < length else { return nil }
        let at = points.firstIndex { $0.offset > offset } ?? points.count - 1
        var low = points[at - 1], high = points[at]
        while low.drift != high.drift, high.index - low.index > 1 {
            // The index lies between the two drifts' answers.
            let guess = offset - (low.drift + high.drift) / 2
            let middle = min(max(guess, low.index + 1), high.index - 1)
            guard let p = answered(near: middle, low: low.index, high: high.index, prefix: prefix) else { break }
            add(p)
            if p.offset <= offset { low = p } else { high = p }
        }
        return (low, high)
    }

    /// The point at `index`, or at the closest index between `low` and `high` that has one (inside an emoji there is none).
    private func answered(near index: Int, low: Int, high: Int, prefix: Prefix) -> Point? {
        for step in 0...8 {
            for i in step == 0 ? [index] : [index + step, index - step] where i > low && i < high {
                if let o = prefix(i) { return Point(index: i, offset: o) }
            }
        }
        return nil
    }

    private mutating func add(_ p: Point) {
        guard let at = points.firstIndex(where: { $0.index >= p.index }), points[at].index != p.index else { return }
        points.insert(p, at: at)
    }
}
