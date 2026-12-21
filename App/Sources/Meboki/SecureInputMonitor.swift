import AppKit
import ApplicationServices
import Carbon
import MebokiCore

/// The one place that looks at macOS Secure Input (`IsSecureEventInputEnabled`) and says whether text may be read
/// (`SecureInputRule`). Watches app switches at all times, not only while the automatic check runs.
@MainActor
final class SecureInputMonitor {
    static let shared = SecureInputMonitor()

    /// The user's switch, whether a cloud model checks, and the app's category. Until set, the flag always blocks.
    var context: ((pid_t) -> (switchOn: Bool, usingCloud: Bool, category: AppCategory?))?
    /// Text may have become readable: the flag went off, or the user switched apps while it was on.
    var onMaybeReadable: (() -> Void)?

    private var rule = SecureInputRule(app: NSWorkspace.shared.frontmostApplication?.processIdentifier)
    private var timer: Timer?

    var isOn: Bool { IsSecureEventInputEnabled() }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                // Meboki's own windows count as an app here: coming back from Settings is a switch.
                guard let self, let app else { return }
                let on = self.isOn
                self.rule.activated(app.processIdentifier, secureInputOn: on)
                guard on else { return }
                self.watch()
                // Once focus has settled in the app: `FocusTracker` doesn't look again on a return to the same app.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.onMaybeReadable?() }
            }
        }
        if isOn { watch() }
    }

    func access(pid: pid_t) -> SecureInputRule.Access {
        let on = isOn
        if on { watch() }
        let c = context?(pid) ?? (switchOn: false, usingCloud: false, category: nil)
        return rule.access(app: pid, secureInputOn: on, switchOn: c.switchOn, usingCloud: c.usingCloud,
                           category: c.category)
    }

    /// `el` of app `pid` may be read now.
    func mayRead(_ el: AXUIElement, pid: pid_t) -> Bool {
        switch access(pid: pid) {
        case .open: true
        case .bypassed: AX.isConfirmedPlainText(el)
        case .blocked: false
        }
    }

    /// macOS doesn't tell when the flag goes off: looks once a second, only while it is on.
    private func watch() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isOn else { return }
                self.timer?.invalidate()
                self.timer = nil
                self.rule.observed(secureInputOn: false)
                self.onMaybeReadable?()
            }
        }
    }
}
