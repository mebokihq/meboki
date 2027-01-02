import AppKit
import ApplicationServices
import MebokiCore

/// Apple Pages, ⌃⌥G with a text box or a table cell selected but no caret in its text: the focused element is the
/// box (`AXLayoutItem`) or the table (`AXTable`), which hold no text, so the check said no text field is focused.
/// This opens the text first, as a click by the user would; the check then reads an ordinary `AXTextArea`.
/// Only Pages, and only for the shortcut: the automatic check never moves the caret.
///
/// Probed 2027-01-02, Pages 12.1:
/// - Box: its text area is a child; setting `AXSelectedTextRange` there puts the caret in it.
/// - Cell: has no text element and no usable action until it is edited. One click on a selected cell opens it. Events
///   posted to the process are ignored, so it is a normal click with the pointer put back. ⌥⏎ must not be used: in
///   the last row it adds a row to the table.
/// - A cell with a formula opens the formula editor (a text area outside the table): closed again, never checked.
enum PagesSelection {
    static let bundleID = "com.apple.iWork.Pages"

    /// Opens the selected box's or cell's text when `app` is Pages and one of them is selected. Otherwise, or when
    /// it can't be opened, nothing changes and the check reports what it finds.
    static func openText(in app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard app.bundleIdentifier == bundleID, let el = AX.focusedElement(pid: pid) else { return }
        switch AX.string(el, kAXRoleAttribute) {
        case kAXLayoutItemRole as String: openBox(el, pid: pid)
        case kAXTableRole as String: openCell(of: el, pid: pid)
        default: return
        }
    }

    private static func openBox(_ box: AXUIElement, pid: pid_t) {
        // Several objects selected: no telling which one is meant.
        if let parent = AX.copy(box, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID() {
            let selected = children(parent as! AXUIElement).filter { AX.copy($0, kAXSelectedAttribute) as? Bool == true }
            guard selected.count <= 1 else { return }
        }
        let areas = children(box).filter { AX.string($0, kAXRoleAttribute) == kAXTextAreaRole as String }
        guard areas.count == 1, let area = areas.first,
              let length = (AX.string(area, kAXValueAttribute) as NSString?)?.length else { return }
        var end = CFRange(location: length, length: 0)
        guard let value = AXValueCreate(.cfRange, &end) else { return }
        AXUIElementSetAttributeValue(area, kAXSelectedTextRangeAttribute as CFString, value)
        let opened = waitForFocus(pid: pid) { CFEqual($0, area) } != nil
        Log.write("pages: text box selected, \(opened ? "opened its text" : "its text didn't open")")
    }

    private static func openCell(of table: AXUIElement, pid: pid_t) {
        // A cell with a control inside (children) isn't clicked: that would change its value.
        guard let cells = AX.copy(table, kAXSelectedCellsAttribute) as? [AXUIElement], cells.count == 1,
              let cell = cells.first, children(cell).isEmpty,
              let point = AX.axFrame(cell).flatMap(SelectedCell.clickPoint(in:)) else { return }
        // The click goes to whatever is at that point: it must be this very cell (not scrolled away or covered).
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              let hit = element(at: point), CFEqual(hit, cell) else {
            Log.write("pages: table cell selected, but it can't be clicked where it is")
            return
        }
        click(point)
        let area = waitForFocus(pid: pid) { AX.string($0, kAXRoleAttribute) == kAXTextAreaRole as String }
        guard let area else {
            Log.write("pages: table cell selected, its text didn't open")
            return
        }
        if let parent = AX.copy(area, kAXParentAttribute), CFGetTypeID(parent) == AXUIElementGetTypeID(),
           AX.string(parent as! AXUIElement, kAXRoleAttribute) == kAXCellRole as String {
            Log.write("pages: table cell selected, opened its text")
            return
        }
        // The formula editor: Esc closes it unchanged.
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, AX.isFocused(area, pid: pid) else { return }
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)
            e?.flags = []
            e?.post(tap: .cghidEventTap)
        }
        let closed = waitForFocus(pid: pid) { !CFEqual($0, area) } != nil
        Log.write("pages: the selected table cell holds a formula; \(closed ? "left as it was" : "its editor didn't close")")
    }

    private static func click(_ point: CGPoint) {
        let pointer = CGEvent(source: nil)?.location
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            e?.setIntegerValueField(.mouseEventClickState, value: 1)
            e?.flags = []  // ⌃⌥ of the shortcut may still be down: a ⌃-click opens the context menu
            e?.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.02)
        }
        if let pointer { CGWarpMouseCursorPosition(pointer) }
    }

    private static func element(at point: CGPoint) -> AXUIElement? {
        var hit: AXUIElement?
        let result = AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &hit)
        return result == .success ? hit : nil
    }

    private static func children(_ el: AXUIElement) -> [AXUIElement] {
        (AX.copy(el, kAXChildrenAttribute) as? [AXUIElement]) ?? []
    }

    private static func waitForFocus(pid: pid_t, until done: (AXUIElement) -> Bool) -> AXUIElement? {
        let deadline = Date().addingTimeInterval(0.6)
        repeat {
            if let f = AX.focusedElement(pid: pid), done(f) { return f }
            Thread.sleep(forTimeInterval: 0.02)
        } while Date() < deadline
        return nil
    }
}
