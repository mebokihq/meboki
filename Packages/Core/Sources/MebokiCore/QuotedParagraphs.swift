import Foundation

/// Which paragraphs of a mail reply are quoted text: the message being answered, which the user didn't write.
///
/// The mail app knows each paragraph's quote level, but asking costs a few milliseconds per paragraph and a long
/// thread has hundreds. Answers are kept and lined up with the next text by the paragraphs that stayed the same
/// before and after an edit, so typing asks again only for the edited paragraph. Paragraphs are the check's own
/// (`ProofreadEngine.chunks`), ranges UTF-16. Nothing is guessed from the text ("On … wrote:", ">").
public struct QuotedParagraphs: Sendable {
    private struct Entry: Sendable {
        var text: String
        /// Nil: not known yet.
        var quoted: Bool?
    }

    private var entries: [Entry] = []
    /// After this many unanswered questions in a row, the rest isn't asked in this call: each may wait for a timeout.
    static let maxMisses = 3

    public init() {}

    /// The paragraphs of `text` a check should leave out.
    ///
    /// - `near`: only paragraphs touching it (and the cursor's) are asked about; nil asks about all of them.
    /// - `cursor`: its paragraph is asked about first and every time, since the user may just have moved it out of
    ///   the quote.
    /// - `fresh`: forgets the earlier answers.
    /// - `isQuoted`: the app's answer for a paragraph; nil when it gives none. That paragraph is checked, as it
    ///   was before quotes were known, and asked about again next time.
    public mutating func excluded(in text: String, near: NSRange? = nil, cursor: Int? = nil, fresh: Bool = false,
                                  isQuoted: (NSRange) -> Bool?) -> [NSRange] {
        let ns = text as NSString
        let ranges = ProofreadEngine.chunks(of: text)
        var now = ranges.map { Entry(text: ns.substring(with: $0), quoted: nil) }
        if !fresh { carry(to: &now) }

        var order = Array(ranges.indices)
        var cursorParagraph: Int?
        if let c = cursor {
            func distance(_ i: Int) -> Int {
                let r = ranges[i]
                return c < r.location ? r.location - c : max(0, c - NSMaxRange(r))
            }
            order.sort { (distance($0), $0) < (distance($1), $1) }
            cursorParagraph = order.first.flatMap { distance($0) == 0 ? $0 : nil }
        }
        if let v = near {
            order = order.filter { i in
                i == cursorParagraph || (ranges[i].location <= NSMaxRange(v) && v.location <= NSMaxRange(ranges[i]))
            }
        }
        var misses = 0
        for i in order where now[i].quoted == nil || i == cursorParagraph {
            if misses >= Self.maxMisses { break }
            if let answer = isQuoted(ranges[i]) {
                now[i].quoted = answer
                misses = 0
            } else {
                now[i].quoted = nil
                misses += 1
            }
        }
        entries = now
        return ranges.indices.filter { now[$0].quoted == true }.map { ranges[$0] }
    }

    /// Takes the known answers over for the paragraphs that are the same at the start and at the end.
    private func carry(to now: inout [Entry]) {
        let shared = min(entries.count, now.count)
        var head = 0
        while head < shared, entries[head].text == now[head].text {
            now[head].quoted = entries[head].quoted
            head += 1
        }
        var tail = 0
        while tail < shared - head, entries[entries.count - 1 - tail].text == now[now.count - 1 - tail].text {
            now[now.count - 1 - tail].quoted = entries[entries.count - 1 - tail].quoted
            tail += 1
        }
    }
}
