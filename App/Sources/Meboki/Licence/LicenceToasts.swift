import AppKit
import MebokiCore

/// A licence toast (PLAN.md §6 "Where the user meets the paywall", design_code.md §8.9): the two trial toasts and
/// the free-mode reminders. Each one's button opens Settings › Licence and hands it the Buy link's `source`.
enum LicenceToast: Equatable {
    case trial(TrialToast)
    case reminder(FreeReminder)

    struct Text {
        let title: String
        let detail: String
        let symbol: String
        let actionTitle: String
    }

    var buySource: BuySource {
        switch self {
        case .trial(let t): t.buySource
        case .reminder(let r): r.buySource
        }
    }

    /// One log-safe word.
    var logName: String {
        switch self {
        case .trial(.twoDaysLeft): "2-days-left toast"
        case .trial(.lastDay): "last-day toast"
        case .reminder(let r):
            switch r.trigger {
            case .afterCheck: "free-mode reminder \(r.step) (after a check)"
            case .fallback: "free-mode reminder \(r.step) (fallback)"
            }
        }
    }

    /// The copy; `hotkey` is the check shortcut as shown (⌃⌥G).
    func text(hotkey: String) -> Text {
        switch self {
        case .trial(.twoDaysLeft):
            return Text(title: String(localized: "2 days of the full trial left"),
                        detail: String(localized: "Only days you check text count. Then Meboki checks only on \(hotkey)."),
                        symbol: "clock", actionTitle: String(localized: "Details"))
        case .trial(.lastDay):
            return Text(title: String(localized: "Last day of the full trial"),
                        detail: String(localized: "From tomorrow Meboki checks only on \(hotkey)"),
                        symbol: "clock", actionTitle: String(localized: "Details"))
        case .reminder(let r):
            let title: String
            let detail: String
            switch r.trigger {
            case .afterCheck(let n):
                title = n == 1 ? String(localized: "1 mistake found") : String(localized: "\(n) mistakes found")
                detail = r.isLast ? String(localized: "Last reminder: with a licence, Meboki underlines them as you type.")
                    : String(localized: "With a licence, Meboki underlines them as you type.")
            case .fallback:
                title = String(localized: "Meboki is in free mode")
                detail = r.isLast
                    ? String(localized: "Last reminder: press \(hotkey) to check any text, or unlock underlines as you type.")
                    : String(localized: "Press \(hotkey) to check any text, or unlock underlines as you type.")
            }
            return Text(title: title, detail: detail, symbol: "lock.open", actionTitle: String(localized: "Unlock"))
        }
    }

    /// 10 s: long enough to reach the button.
    static let duration: TimeInterval = 10
}

#if DEBUG
/// DEBUG `--licence-toast-demo twoDays|lastDay|reminder1|reminder3|fallback [--island] [--dark]`: the toast (or
/// the island message) with that licence toast's copy, over a fake field. Never takes the keyboard. Prints the
/// window number for `screencapture -l`.
@MainActor
enum LicenceToastDemo {
    private static let toast = ToastPanel()
    private static let island = IslandPanel()

    static func show(_ args: [String]) {
        let name = args.firstIndex(of: "--licence-toast-demo").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil }
        let which: LicenceToast
        switch name {
        case "lastDay": which = .trial(.lastDay)
        case "reminder1": which = .reminder(FreeReminder(step: 1, trigger: .afterCheck(mistakes: 3)))
        case "reminder1one": which = .reminder(FreeReminder(step: 1, trigger: .afterCheck(mistakes: 1)))
        case "reminder3": which = .reminder(FreeReminder(step: 3, trigger: .afterCheck(mistakes: 4)))
        case "fallback": which = .reminder(FreeReminder(step: 2, trigger: .fallback))
        case "fallback3": which = .reminder(FreeReminder(step: 3, trigger: .fallback))
        default: which = .trial(.twoDaysLeft)
        }
        NSApp.appearance = NSAppearance(named: args.contains("--dark") ? .darkAqua : .aqua)
        let t = which.text(hotkey: "⌃⌥G")
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let field = CGRect(x: screen.midX - 300, y: screen.midY, width: 600, height: 40)
        if args.contains("--island") {
            island.showMessage(kind: .info, title: t.title, detail: t.detail, symbol: t.symbol, actionTitle: t.actionTitle,
                               action: {}, field: field, duration: 600)
            print("island window \(island.windowNumber) \(island.frame)")
        } else {
            toast.show(ToastContent(kind: .info, title: t.title, detail: t.detail, symbol: t.symbol,
                                    actionTitle: t.actionTitle, action: {}, duration: 600), field: nil, topCenter: true)
            print("toast window \(toast.windowNumber) \(toast.frame)")
        }
        print("source \(which.buySource.rawValue)")
        fflush(stdout)
    }
}
#endif
