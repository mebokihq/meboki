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

    /// The copy; `hotkey` is the check shortcut as shown (⌃⌥G). From `ValueCount.threshold` fixes the trial toasts
    /// lead with `tally` ("143 mistakes fixed so far") and the fallback reminder with `trialTally` (PLAN.md §6
    /// "Value count"); below it, or without a count, the plain wording.
    func text(hotkey: String, tally: FixTally? = nil, trialTally: FixTally? = nil) -> Text {
        let soFar = ValueCount.shows(tally) ? tally.map { ValueCountText.fixedSoFar($0.total) } : nil
        switch self {
        case .trial(.twoDaysLeft):
            if let soFar {
                return Text(title: soFar, detail: String(localized: "2 days of the full trial left. Only days you check text count."),
                            symbol: "checkmark.circle", actionTitle: String(localized: "Details"))
            }
            return Text(title: String(localized: "2 days of the full trial left"),
                        detail: String(localized: "Only days you check text count. Then Meboki checks only on \(hotkey)."),
                        symbol: "clock", actionTitle: String(localized: "Details"))
        case .trial(.lastDay):
            if let soFar {
                return Text(title: soFar, detail: String(localized: "Last day of the full trial. From tomorrow Meboki checks only on \(hotkey)."),
                            symbol: "checkmark.circle", actionTitle: String(localized: "Details"))
            }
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
                // With a count, the count is the title ("143 mistakes fixed in your trial"); the detail stays.
                title = ValueCount.shows(trialTally) ? ValueCountText.fixedInTrial(trialTally?.total ?? 0)
                    : String(localized: "Meboki is in free mode")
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

/// The fix count's wording (PLAN.md §6 "Value count"). Shown only from `ValueCount.threshold` fixes, so the
/// counts are always plural; numbers are formatted for the locale (1,204).
enum ValueCountText {
    static func fixedSoFar(_ n: Int) -> String {
        let count = n.formatted()
        return String(localized: "\(count) mistakes fixed so far")
    }

    static func fixedInTrial(_ n: Int) -> String {
        let count = n.formatted()
        return String(localized: "\(count) mistakes fixed in your trial")
    }

    static func fixedOnThisMac(_ n: Int) -> String {
        let count = n.formatted()
        return String(localized: "Meboki has fixed \(count) mistakes on this Mac")
    }

    /// "61 grammar · 52 spelling · 30 punctuation": the three largest categories.
    static func categories(_ tally: FixTally) -> String {
        tally.top(3).map { item in
            let count = item.count.formatted()
            switch item.category {
            case .spelling: return String(localized: "\(count) spelling")
            case .grammar: return String(localized: "\(count) grammar")
            case .clarity: return String(localized: "\(count) clarity")
            case .punctuation: return String(localized: "\(count) punctuation")
            case .rewrite: return String(localized: "\(count) rewrites")
            }
        }.joined(separator: " · ")
    }
}

#if DEBUG
/// DEBUG `--fixes <n>` for the demos: a fix count of about n, split over the categories like real use.
enum DemoFixes {
    static func tally(_ args: [String]) -> FixTally? {
        guard let i = args.firstIndex(of: "--fixes"), args.indices.contains(i + 1), let n = Int(args[i + 1]), n > 0
        else { return nil }
        let grammar = n * 43 / 100, spelling = n * 36 / 100, clarity = n * 3 / 100
        return FixTally([.grammar: grammar, .spelling: spelling, .clarity: clarity,
                         .punctuation: n - grammar - spelling - clarity])
    }
}

/// DEBUG `--licence-toast-demo twoDays|lastDay|reminder1|reminder3|fallback [--fixes <n>] [--island] [--dark]`: the toast (or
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
        let tally = DemoFixes.tally(args)
        let t = which.text(hotkey: "⌃⌥G", tally: tally, trialTally: tally)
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
