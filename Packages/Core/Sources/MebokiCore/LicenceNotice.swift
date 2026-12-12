import Foundation

/// Which one-time licence notice is due (PLAN.md §6 "App-side licensing" › "Where the user meets the paywall").
/// Pure: the app feeds it the entitlement, the stored flags and whether onboarding is in the way.
public enum LicenceNotice: Sendable, Equatable {
    /// The trial ended: the "Your trial has ended" window.
    case trialEnded
    /// The stored key was refunded or cancelled (`kid`): the "no longer valid" window.
    case revoked(kid: String)
    /// The stored key expired (`kid`): the same window, other wording.
    case expired(kid: String)
}

/// The notice flags the app keeps in its settings.
public struct LicenceNoticeFlags: Sendable, Equatable {
    public var trialEndNoticeShown: Bool
    public var lastDayNoticeShown: Bool
    public var revokedNoticeShownKid: String?
    /// The "2 days of the full trial left" toast was shown (once, ever).
    public var twoDaysNoticeShown: Bool
    /// The day (`yyyy-MM-dd`) the app first saw free mode after the trial; the reminders count from it.
    public var freeModeSince: String?
    /// How many free-mode reminders are done (0…3); a skipped one counts as done.
    public var freeReminderStep: Int
    /// The day the last free-mode reminder was shown: at most one a day.
    public var lastReminderDay: String?
    /// Settings › Licence › Licence reminders (on by default).
    public var remindersOn: Bool

    public init(trialEndNoticeShown: Bool = false, lastDayNoticeShown: Bool = false, revokedNoticeShownKid: String? = nil,
                twoDaysNoticeShown: Bool = false, freeModeSince: String? = nil, freeReminderStep: Int = 0,
                lastReminderDay: String? = nil, remindersOn: Bool = true) {
        self.trialEndNoticeShown = trialEndNoticeShown
        self.lastDayNoticeShown = lastDayNoticeShown
        self.revokedNoticeShownKid = revokedNoticeShownKid
        self.twoDaysNoticeShown = twoDaysNoticeShown
        self.freeModeSince = freeModeSince
        self.freeReminderStep = freeReminderStep
        self.lastReminderDay = lastReminderDay
        self.remindersOn = remindersOn
    }

    /// The flags after `notice` was shown. A key notice also settles the trial-end notice: one notice at the end
    /// of the trial, never a second one after the key is removed.
    public func marking(_ notice: LicenceNotice) -> LicenceNoticeFlags {
        var f = self
        f.trialEndNoticeShown = true
        switch notice {
        case .trialEnded: break
        case .revoked(let kid), .expired(let kid): f.revokedNoticeShownKid = kid
        }
        return f
    }

    /// The flags after a trial toast was shown. The last-day toast also settles the 2-days one.
    public func marking(_ toast: TrialToast) -> LicenceNoticeFlags {
        var f = self
        f.twoDaysNoticeShown = true
        if toast == .lastDay { f.lastDayNoticeShown = true }
        return f
    }

    /// The flags after a free-mode reminder was shown on `today`: its step and every earlier one are done.
    public func marking(_ reminder: FreeReminder, today: String) -> LicenceNoticeFlags {
        var f = self
        f.freeReminderStep = max(f.freeReminderStep, reminder.step)
        f.lastReminderDay = today
        return f
    }
}

/// A toast during the trial (PLAN.md §6 "Where the user meets the paywall").
public enum TrialToast: Sendable, Equatable {
    /// The 6th active day: "2 days of the full trial left".
    case twoDaysLeft
    /// The 7th active day: "Last day of the full trial".
    case lastDay

    public var buySource: BuySource { self == .twoDaysLeft ? .trialTwoDays : .trialLastDay }
}

/// A free-mode reminder after the trial (PLAN.md §6 "Where the user meets the paywall"): at most three, days
/// apart, only while the end of the trial is the reason for free mode.
public struct FreeReminder: Sendable, Equatable {
    /// Days after the start of free mode on which steps 1, 2 and 3 become due.
    public static let days = [3, 14, 45]
    /// Days without a check, after a step's day, before the fallback shows it.
    public static let fallbackQuietDays = 3

    public enum Trigger: Sendable, Equatable {
        /// A hotkey check just found this many mistakes (never 0).
        case afterCheck(mistakes: Int)
        /// No check for a while: shown at a quiet moment after launch or wake.
        case fallback
    }

    /// 1, 2 or 3.
    public let step: Int
    public let trigger: Trigger

    public init(step: Int, trigger: Trigger) {
        self.step = step
        self.trigger = trigger
    }

    /// The third reminder says it is the last one.
    public var isLast: Bool { step >= Self.days.count }

    public var buySource: BuySource {
        switch step {
        case 1: .reminder1
        case 2: .reminder2
        default: .reminder3
        }
    }
}

/// Where a Buy click came from: one word added to the checkout link (`?source=`), nothing else. It names the
/// button or notice that was clicked and identifies no one.
public enum BuySource: String, Sendable, CaseIterable {
    case trialTwoDays = "trial-2days"
    case trialLastDay = "trial-lastday"
    case trialEnded = "trial-ended"
    case reminder1 = "reminder-1"
    case reminder2 = "reminder-2"
    case reminder3 = "reminder-3"
    case popover
    case settings

    /// `checkout` with `?source=<value>` (a query it already has is kept, an older `source` replaced).
    public func url(checkout: URL) -> URL {
        guard var c = URLComponents(url: checkout, resolvingAgainstBaseURL: false) else { return checkout }
        c.queryItems = (c.queryItems ?? []).filter { $0.name != "source" } + [URLQueryItem(name: "source", value: rawValue)]
        return c.url ?? checkout
    }
}

/// Day strings (`yyyy-MM-dd`, as `TrialClock` writes them) as whole days.
enum DayString {
    private static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    static func date(_ s: String) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    /// Whole days from `a` to `b` (negative when `b` is earlier); nil for a malformed string.
    static func days(from a: String, to b: String) -> Int? {
        guard let da = date(a), let db = date(b) else { return nil }
        return calendar.dateComponents([.day], from: da, to: db).day
    }
}

public enum LicenceNotices {
    /// The window notice due now, if any. Called at launch, when the entitlement changes and when onboarding
    /// closes; the answer depends only on the current state, so each call is safe to repeat.
    /// - `kid`: the stored key's ID (nil without a key), for the per-key notice.
    /// - `onboardingBusy`: onboarding isn't done or its window is open; nothing shows over it.
    public static func windowNotice(entitlement: Entitlement, kid: String?, flags: LicenceNoticeFlags,
                                    onboardingBusy: Bool) -> LicenceNotice? {
        guard !onboardingBusy, case .free(let reason) = entitlement else { return nil }
        switch reason {
        case .trialEnded:
            return flags.trialEndNoticeShown ? nil : .trialEnded
        case .revoked, .expired:
            guard let kid, flags.revokedNoticeShownKid != kid else { return nil }
            return reason == .revoked ? .revoked(kid: kid) : .expired(kid: kid)
        }
    }

    /// The trial toast due now, if any: on the 6th active day "2 days left", on the 7th "Last day", each once,
    /// after the day's first check (`todayCounted`), and not while onboarding is open. A user who reaches the 7th
    /// day without the 6th toast gets only the last-day one. Never for a licensed user or in free mode.
    /// - `daysLeft`: `TrialClock.daysLeft` (today counts as left once it is stored, so 1 is the last day).
    public static func trialToastDue(entitlement: Entitlement, daysLeft: Int, todayCounted: Bool,
                                     flags: LicenceNoticeFlags, onboardingBusy: Bool) -> TrialToast? {
        guard !onboardingBusy, todayCounted, case .trial = entitlement else { return nil }
        switch daysLeft {
        case 1: return flags.lastDayNoticeShown ? nil : .lastDay
        case 2: return flags.twoDaysNoticeShown || flags.lastDayNoticeShown ? nil : .twoDaysLeft
        default: return nil
        }
    }

    /// The day to store as `freeModeSince`, when it should be set now: free mode because the trial ended, and
    /// none stored yet. A user already in free mode when this rule arrives starts today, so they get every step.
    public static func freeModeStart(entitlement: Entitlement, flags: LicenceNoticeFlags, today: String) -> String? {
        guard entitlement == .free(.trialEnded), flags.freeModeSince == nil else { return nil }
        return today
    }

    /// The free-mode reminder due now, if any (PLAN.md §6 "Where the user meets the paywall").
    /// - Only in free mode because the trial ended (never after a revoked or expired key), with reminders on.
    /// - Step n is due from `FreeReminder.days[n-1]` days after `freeModeSince`. When several are due (the Mac
    ///   was off), only the latest is returned; marking it settles the earlier ones. At most one a day.
    /// - `today`: today's day string, never earlier than the latest day seen (`TrialClock.today`); a clock turned
    ///   back brings nothing new.
    /// - `afterCheck`: the mistakes a hotkey check just found (0 shows nothing); nil asks for the fallback, which
    ///   needs `FreeReminder.fallbackQuietDays` past the step's day and as many days since `lastCheckDay`.
    public static func freeReminderDue(entitlement: Entitlement, flags: LicenceNoticeFlags, today: String,
                                       lastCheckDay: String?, afterCheck: Int?) -> FreeReminder? {
        guard entitlement == .free(.trialEnded), flags.remindersOn, let since = flags.freeModeSince,
              flags.freeReminderStep < FreeReminder.days.count else { return nil }
        if let last = flags.lastReminderDay, last >= today { return nil }
        guard let elapsed = DayString.days(from: since, to: today), elapsed >= 0 else { return nil }
        let step = FreeReminder.days.filter { $0 <= elapsed }.count
        guard step > flags.freeReminderStep else { return nil }
        if let n = afterCheck {
            return n > 0 ? FreeReminder(step: step, trigger: .afterCheck(mistakes: n)) : nil
        }
        // Fallback: the step's day is a few days back, and no check ran in the last few days.
        let quiet = FreeReminder.fallbackQuietDays
        guard elapsed - FreeReminder.days[step - 1] >= quiet else { return nil }
        if let checked = lastCheckDay, let gap = DayString.days(from: checked, to: today), gap < quiet { return nil }
        return FreeReminder(step: step, trigger: .fallback)
    }
}
