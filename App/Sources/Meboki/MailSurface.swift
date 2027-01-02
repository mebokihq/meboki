import AppKit
import ApplicationServices
import MebokiCore

/// Apple Mail's compose area. Only Mail is handled here (by bundle ID): every other app keeps its old path.
///
/// A reply's body is one field holding both what the user types and the message being answered, so the check also
/// underlined the other person's mistakes (user report, 2026-12-28). Mail keeps that message in `<blockquote>`, and
/// WebKit says so for each character (`AX.isQuoted`). This surface is the plain single field
/// (`SingleFieldSurface`) that also names the quoted paragraphs, and the check leaves them out. Reading, selecting,
/// measuring and writing are unchanged. Quoted text the user selects is still checked with ⌃⌥G.
final class MailComposeSurface: SingleFieldSurface {
    override var excludedParagraphs: ExcludedParagraphsReader? {
        nonisolated(unsafe) let el = element
        return { text, near, cursor, fresh in
            let started = Date()
            let out = MailQuotes.excluded(el, text: text, near: near, cursor: cursor, fresh: fresh)
            if fresh {
                Log.write("mail: \(out.count) quoted paragraph(s) left out"
                    + String(format: " (%.0f ms)", Date().timeIntervalSince(started) * 1000))
            }
            return out
        }
    }
}

/// The quoted paragraphs known for the last compose areas. Kept per element, not per surface: a check, its review
/// and the automatic check each make their own surface for the same field.
private enum MailQuotes {
    nonisolated(unsafe) private static var known: [(element: AXUIElement, quotes: QuotedParagraphs)] = []
    private static let lock = NSLock()

    static func excluded(_ el: AXUIElement, text: String, near: NSRange?, cursor: Int?, fresh: Bool) -> [NSRange] {
        // The lock isn't held while Mail answers.
        var quotes = lock.withLock { known.first { CFEqual($0.element, el) }?.quotes } ?? QuotedParagraphs()
        let ns = text as NSString
        let out = quotes.excluded(in: text, near: near, cursor: cursor, fresh: fresh) { r in
            let first = ns.rangeOfComposedCharacterSequence(at: r.location)
            // A list item starts with its label, which has no place of its own: its last character then.
            return AX.isQuoted(el, first, in: text)
                ?? AX.isQuoted(el, ns.rangeOfComposedCharacterSequence(at: NSMaxRange(r) - 1), in: text)
        }
        lock.withLock {
            known.removeAll { CFEqual($0.element, el) }
            known.append((el, quotes))
            if known.count > 8 { known.removeFirst(known.count - 8) }
        }
        return out
    }
}

/// Apple Mail only (by bundle ID), and there only the message body (an editable web area). Last in
/// `SurfaceResolver`, so it only takes what fell back to the single field; the subject and address fields still do.
struct MailComposeStrategy: SurfaceStrategy {
    static let bundleID = "com.apple.mail"
    var name: String { "mail compose" }

    func surface(for focused: AXUIElement, pid: pid_t) -> TextSurface? {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == Self.bundleID,
              AX.isEditableWebArea(focused) else { return nil }
        return MailComposeSurface(focused)
    }
}
