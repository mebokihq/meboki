import AppKit
import ApplicationServices
import MebokiCore

/// A text area in Apple Pages (body, text box, table cell, header): exactly the single field, except for where its
/// words end. Pages' `AXBoundsForRange` covers the whole line slot: the space before and after the paragraph and
/// the line spacing too (12 pt text with 6 pt after it: 20 pt high, probed 2027-01-02), so the wave was drawn that
/// much too low. For an empty range it gives the caret, which is as tall as the letters (`CaretTrim`).
///
/// Every page's body holds the text of all pages, and for a word on another page it answers with its own whole frame:
/// that drew one wave across the bottom of the page. Such a word gets a rect outside the page, so it counts as
/// placed but off screen.
final class PagesTextSurface: SingleFieldSurface {
    override func bounds(_ range: NSRange, text: String) -> CGRect? {
        guard let r = super.bounds(range, text: text) else { return nil }
        if let away = onAnotherPage(range, text: text) { return away }
        // Several lines: each is cut by itself in `lineRects`.
        let carets = self.carets(in: range, text: text)
        guard let a = carets.first, carets.allSatisfy({ abs($0.midY - a.midY) < max($0.height, a.height) / 2 }) else { return r }
        return CaretTrim.trim(r, to: carets)
    }

    override func lineRects(_ range: NSRange, in text: String) -> [CGRect]? {
        if let away = onAnotherPage(range, text: text) { return [away] }
        guard let lines = super.lineRects(range, in: text) else { return nil }
        // One line: the same rect as `bounds`, which the review compares it with.
        if lines.count == 1 { return bounds(range, text: text).map { [$0] } }
        let carets = self.carets(in: range, text: text, all: true)
        return lines.map { CaretTrim.trim($0, to: carets) }
    }

    /// A rect above or below this page when `range` starts on another one (its first character "fills" the field).
    private func onAnotherPage(_ range: NSRange, text: String) -> CGRect? {
        let ns = text as NSString
        guard range.length > 0, NSMaxRange(range) <= ns.length, let page = frame(),
              let r = super.bounds(ns.rangeOfComposedCharacterSequence(at: range.location), text: text),
              CaretTrim.fills(r, page) else { return nil }
        let before = visibleCharacterRange().map { range.location < $0.location } ?? false
        return CGRect(x: page.minX, y: before ? page.maxY + page.height : page.minY - page.height, width: 1, height: 1)
    }

    /// The caret at the start, the middle and the end of `range`; `all`: before every character (a range that wraps).
    private func carets(in range: NSRange, text: String, all: Bool = false) -> [CGRect] {
        let ns = text as NSString
        guard range.length > 0, NSMaxRange(range) <= ns.length else { return [] }
        var at = [range.location, ns.rangeOfComposedCharacterSequence(at: range.location + range.length / 2).location]
        if all {
            var i = range.location
            at = []
            while i < NSMaxRange(range), at.count < 400 {
                at.append(i)
                i = NSMaxRange(ns.rangeOfComposedCharacterSequence(at: i))
            }
        }
        at.append(NSMaxRange(range))
        return at.compactMap { AX.nativeBounds(element, NSRange(location: $0, length: 0)) }
    }
}

/// Pages only (by bundle ID). Last in `SurfaceResolver`: it takes what fell back to the single field.
struct PagesTextStrategy: SurfaceStrategy {
    var name: String { "pages text" }

    func surface(for focused: AXUIElement, pid: pid_t) -> TextSurface? {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == PagesSelection.bundleID,
              AX.string(focused, kAXRoleAttribute) == kAXTextAreaRole as String else { return nil }
        return PagesTextSurface(focused)
    }
}
