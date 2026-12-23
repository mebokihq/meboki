import AppKit
import ApplicationServices
import MebokiCore

/// Microsoft Word for Mac. Only Word is handled here (by bundle ID): every other app keeps its old path.
///
/// **Cold document.** After a launch Word keeps its pages out of the accessibility tree: the focused element is a
/// pane (`AXSplitGroup`) whose document area (`AXLayoutArea`) has no pages yet, also after clicks into the text,
/// and Word posts no focus change (probed 2026-12-23, Word 16.118: ⌃⌥G said no text field is focused).
/// `AXEnhancedUserInterface` doesn't wake it; reading the pane's children does: focus moves to the scroll area at
/// once and, about 2 s later, to the page's `AXTextArea`, with a focus notification, so the automatic check
/// follows by itself. `WordWake` recognises the cold pane, reads it, and the hotkey path waits for the page.
///
/// **Tables.** In documents laid out with tables (templates such as Creative Resume or Polished Resume) Word
/// sometimes reports the table, a row, the scroll area or a split group as focused while the clicked cell's own
/// `AXTextArea` says `AXFocused` true. `WordWake.caret(under:)` finds that cell, and `AX.focusedElement` and
/// `FocusTracker` use it, so the hotkey, the automatic check and the focus checks before a write see the cell.
///
/// **Apply.** A paste write moves Word's focus through its panes (`AXScrollArea`, `AXSplitGroup`) for about half a
/// second before it returns to the page, which ended the review after every single Apply. `WordPageSurface` gives
/// the review a short focus grace (`TextSurface.focusGrace`), as Notion has.
enum WordWake {
    static let bundleID = "com.microsoft.Word"

    /// Roles Word reports as focused instead of the text area with the caret: its panes while the document isn't
    /// exposed or during a paste, and in documents made of tables the table, a row or a cell around the clicked
    /// text (Creative Resume template, 2026-12-23: `AXScrollArea`, `AXSplitGroup` and `AXTable` seen).
    private static let paneRoles: Set<String> = ["AXSplitGroup", "AXScrollArea", "AXGroup", "AXLayoutArea",
                                                 "AXTable", "AXRow", "AXColumn", "AXCell"]

    /// How long the hotkey path waits for the page after waking (the page came about 2.3 s after the read).
    static let wait: TimeInterval = 3.5

    /// Bundle ID check per process, cached: `AX.focusedElement` asks it for every app, often.
    nonisolated(unsafe) private static var wordPids: [pid_t: Bool] = [:]

    static func isWord(pid: pid_t) -> Bool {
        lock.lock()
        if let known = wordPids[pid] { lock.unlock(); return known }
        lock.unlock()
        let word = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundleID
        lock.lock()
        if wordPids.count > 256 { wordPids = [:] }
        wordPids[pid] = word
        lock.unlock()
        return word
    }

    /// `el` is one of Word's panes (no text of its own). Reads nothing beyond the element's role.
    static func isPane(_ el: AXUIElement, pid: pid_t) -> Bool {
        guard isWord(pid: pid), let role = AX.string(el, kAXRoleAttribute) else { return false }
        return paneRoles.contains(role)
    }

    /// The text area that has the caret when Word reports one of its panes as focused. In documents made of
    /// tables (templates such as Creative Resume, 2026-12-23) Word often reports the scroll area or a split group
    /// as focused while the clicked cell's own `AXTextArea` says `AXFocused` true (the column around it and the
    /// page keep stale selections but say false). Nil for any other app or element, or when no text area under the
    /// pane says it is focused. Used by `AX.focusedElement` and `FocusTracker`, so every focus test sees the cell.
    static func caret(under el: AXUIElement, pid: pid_t, budget: Int = 600) -> AXUIElement? {
        guard isPane(el, pid: pid) else { return nil }
        var queue = (AX.copy(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        var seen = 0
        while !queue.isEmpty, seen < budget {
            let e = queue.removeFirst()
            seen += 1
            if AX.string(e, kAXRoleAttribute) == kAXTextAreaRole as String {
                if AX.copy(e, kAXFocusedAttribute) as? Bool == true { return e }
                continue
            }
            queue += (AX.copy(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        }
        return nil
    }

    /// `el` is a Word pane whose document area holds no page yet. Reading the subtree (breadth-first, at most
    /// `budget` elements, about 16 when cold) is also what makes Word build its pages.
    static func isCold(_ el: AXUIElement, pid: pid_t, budget: Int = 200) -> Bool {
        guard isPane(el, pid: pid) else { return false }
        var queue = [el]
        var seen = 0
        var layoutArea = false
        while !queue.isEmpty, seen < budget {
            let e = queue.removeFirst()
            seen += 1
            switch AX.string(e, kAXRoleAttribute) ?? "" {
            case kAXTextAreaRole as String: return false
            case "AXLayoutArea": layoutArea = true
            default: break
            }
            queue += (AX.copy(e, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        }
        return layoutArea
    }

    private static let lock = NSLock()
    /// When each Word process was last woken: the page gets focus about 2 s after, so a hotkey press in that time
    /// (or one that woke it) waits for the page instead of reporting the pane.
    nonisolated(unsafe) private static var wokenAt: [pid_t: Date] = [:]

    /// For `FocusTracker` and the hotkey path: wakes a cold Word document. True when `el` was cold (the caller may
    /// look at the focus again; Word also posts the focus change itself once the page is there).
    @discardableResult
    static func nudge(_ el: AXUIElement, pid: pid_t) -> Bool {
        guard isCold(el, pid: pid) else { return false }
        lock.lock()
        wokenAt[pid] = Date()
        if wokenAt.count > 16 { wokenAt = [pid: Date()] }
        lock.unlock()
        Log.write("word: document not exposed yet (focus on \(AX.string(el, kAXRoleAttribute) ?? "?")), read its pane to wake it")
        return true
    }

    /// For the hotkey path: wakes a cold Word document and waits for a page to have focus, up to `wait` after the
    /// wake (this call's, or one `FocusTracker` made a moment before). Nil when `el` isn't a Word pane, Word wasn't
    /// woken recently, or no page got focus in time: a pane focused in a document that was never cold waits for
    /// nothing.
    static func wake(_ el: AXUIElement, pid: pid_t) -> AXUIElement? {
        guard isPane(el, pid: pid) else { return nil }
        nudge(el, pid: pid)
        lock.lock()
        let woken = wokenAt[pid]
        lock.unlock()
        guard let woken, Date().timeIntervalSince(woken) < wait else { return nil }
        let start = Date()
        repeat {
            if let f = AX.focusedElement(pid: pid), !CFEqual(f, el),
               AX.string(f, kAXRoleAttribute) == kAXTextAreaRole as String {
                Log.write(String(format: "word: page has focus after %.1f s", Date().timeIntervalSince(start)))
                return f
            }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date().timeIntervalSince(woken) < wait
        Log.write("word: no page got focus after waking")
        return nil
    }
}

/// A Word page (`AXTextArea`): exactly the single field (`SingleFieldSurface`, which also converts the shared
/// page offsets, `SharedTextFields`), plus a focus grace for the panes Word passes through during a paste.
final class WordPageSurface: TextSurface {
    private let field: SingleFieldSurface

    init(_ element: AXUIElement) {
        field = SingleFieldSurface(element)
    }

    /// Word showed a pane as focused for about 0.5 s during a paste (2026-12-23); the review waits this long.
    var focusGrace: TimeInterval { 1.5 }

    var anchor: AXUIElement { field.anchor }
    var valueElements: [AXUIElement] { field.valueElements }
    var lifeElements: [AXUIElement] { field.lifeElements }
    var placesCaretAfterReview: Bool { field.placesCaretAfterReview }
    func text() -> String? { field.text() }
    var unreadableError: AXError2? { field.unreadableError }
    func selection() -> NSRange? { field.selection() }
    func select(_ range: NSRange, in text: String) -> Bool { field.select(range, in: text) }
    func bounds(_ range: NSRange, text: String) -> CGRect? { field.bounds(range, text: text) }
    func lineRects(_ range: NSRange, in text: String) -> [CGRect]? { field.lineRects(range, in: text) }
    func hasTextBounds(text: String, visible: NSRange?) -> Bool { field.hasTextBounds(text: text, visible: visible) }
    func visibleCharacterRange() -> NSRange? { field.visibleCharacterRange() }
    func visibleFrame() -> CGRect? { field.visibleFrame() }
    func frame() -> CGRect? { field.frame() }
    func isOneTextRun(_ range: NSRange, text: String) -> Bool { field.isOneTextRun(range, text: text) }
    func replace(pid: pid_t, range: NSRange, original: String, replacement: String, expected: String,
                 pasteOnly: Bool, beforeKeystroke: () -> Void) -> Bool {
        field.replace(pid: pid, range: range, original: original, replacement: replacement, expected: expected,
                      pasteOnly: pasteOnly, beforeKeystroke: beforeKeystroke)
    }
    var textFollowsScroll: Bool { field.textFollowsScroll }
    func carry(_ list: inout FixList, to now: String) -> [Int: Int]? { field.carry(&list, to: now) }
    func learnTextFollowsScroll() { field.learnTextFollowsScroll() }
    func owns(_ el: AXUIElement) -> Bool { field.owns(el) }
    func isFocused(pid: pid_t) -> Bool { field.isFocused(pid: pid) }
    var isSecure: Bool { field.isSecure }
    var settlesLate: Bool { field.settlesLate }
    var recreatesOffscreenParagraphs: Bool { field.recreatesOffscreenParagraphs }
    var followsSmallChangesInApplyAll: Bool { field.followsSmallChangesInApplyAll }
    var skipsUntouchedFailuresInApplyAll: Bool { field.skipsUntouchedFailuresInApplyAll }
    var lastWriteLeftFieldUntouched: Bool { field.lastWriteLeftFieldUntouched }
    func writableEdits(_ edits: [Edit], in text: String, scopeLocation: Int) -> [Edit] {
        field.writableEdits(edits, in: text, scopeLocation: scopeLocation)
    }
    var popupGlidesAfterApply: Bool { field.popupGlidesAfterApply }
}

/// Word only (by bundle ID): a page gets a `WordPageSurface`; a cold pane is woken (`WordWake`) and the page that
/// gets focus is resolved again. Last in `SurfaceResolver`, so it only takes what fell back to the single field.
struct WordPagesStrategy: SurfaceStrategy {
    var name: String { "word page" }

    func surface(for focused: AXUIElement, pid: pid_t) -> TextSurface? {
        guard WordWake.isWord(pid: pid) else { return nil }
        if AX.string(focused, kAXRoleAttribute) == kAXTextAreaRole as String { return WordPageSurface(focused) }
        guard let page = WordWake.wake(focused, pid: pid) else { return nil }
        return SurfaceResolver.surface(for: page, pid: pid)
    }
}
