import Foundation
import Testing
@testable import MebokiCore

@Suite struct LicenceNoticeTests {
    let none = LicenceNoticeFlags()

    private func info(_ kid: String) -> LicenceInfo {
        LicenceInfo(kid: kid, email: "a@b.c", type: .personal, seats: 1, issued: Date(), expires: nil, key: "MEBOKI-x.y")
    }

    @Test func trialEndedOnce() {
        let n = LicenceNotices.windowNotice(entitlement: .free(.trialEnded), kid: nil, flags: none, onboardingBusy: false)
        #expect(n == .trialEnded)
        let shown = none.marking(.trialEnded)
        #expect(LicenceNotices.windowNotice(entitlement: .free(.trialEnded), kid: nil, flags: shown, onboardingBusy: false) == nil)
    }

    @Test func waitsForOnboarding() {
        #expect(LicenceNotices.windowNotice(entitlement: .free(.trialEnded), kid: nil, flags: none, onboardingBusy: true) == nil)
    }

    @Test func noWindowInTrialOrLicensed() {
        #expect(LicenceNotices.windowNotice(entitlement: .trial(daysLeft: 3), kid: nil, flags: none, onboardingBusy: false) == nil)
        #expect(LicenceNotices.windowNotice(entitlement: .licensed(info("K1")), kid: "K1", flags: none, onboardingBusy: false) == nil)
    }

    @Test func revokedOncePerKey() {
        let n = LicenceNotices.windowNotice(entitlement: .free(.revoked), kid: "K1", flags: none, onboardingBusy: false)
        #expect(n == .revoked(kid: "K1"))
        let f = none.marking(n!)
        #expect(f.trialEndNoticeShown)
        #expect(LicenceNotices.windowNotice(entitlement: .free(.revoked), kid: "K1", flags: f, onboardingBusy: false) == nil)
        // Another key revoked later gets its own notice.
        #expect(LicenceNotices.windowNotice(entitlement: .free(.revoked), kid: "K2", flags: f, onboardingBusy: false) == .revoked(kid: "K2"))
    }

    @Test func expiredNotice() {
        #expect(LicenceNotices.windowNotice(entitlement: .free(.expired), kid: "K3", flags: none, onboardingBusy: false) == .expired(kid: "K3"))
    }

    @Test func trialEndedNeverAfterKeyNotice() {
        // The key notice settled the end of the trial; removing the key later shows nothing more.
        let f = none.marking(.revoked(kid: "K1"))
        #expect(LicenceNotices.windowNotice(entitlement: .free(.trialEnded), kid: nil, flags: f, onboardingBusy: false) == nil)
    }

    // MARK: Trial toasts

    private func trialToast(_ left: Int, counted: Bool = true, flags: LicenceNoticeFlags = LicenceNoticeFlags(),
                            busy: Bool = false, entitlement: Entitlement? = nil) -> TrialToast? {
        LicenceNotices.trialToastDue(entitlement: entitlement ?? .trial(daysLeft: left), daysLeft: left,
                                     todayCounted: counted, flags: flags, onboardingBusy: busy)
    }

    @Test func lastDayToast() {
        #expect(trialToast(1) == .lastDay)
        #expect(trialToast(1, flags: LicenceNoticeFlags(lastDayNoticeShown: true)) == nil)
        #expect(trialToast(4) == nil)
        #expect(trialToast(1, busy: true) == nil)
        #expect(trialToast(1, entitlement: .licensed(info("K1"))) == nil)
        #expect(trialToast(0, entitlement: .free(.trialEnded)) == nil)
    }

    @Test func twoDaysToastOnTheSixthDay() {
        #expect(trialToast(2) == .twoDaysLeft)
        // Not before the day's first check (today not counted yet: daysLeft 2 is then the 5th day done).
        #expect(trialToast(2, counted: false) == nil)
        #expect(trialToast(1, counted: false) == nil)
        #expect(trialToast(3) == nil)
        // Once.
        let shown = none.marking(.twoDaysLeft)
        #expect(trialToast(2, flags: shown) == nil)
        // The 7th day after it: the last-day toast still comes.
        #expect(trialToast(1, flags: shown) == .lastDay)
        #expect(trialToast(2, entitlement: .licensed(info("K1"))) == nil)
        #expect(trialToast(2, busy: true) == nil)
    }

    @Test func updateOnTheSeventhDayGetsOnlyTheLastDayToast() {
        #expect(trialToast(1) == .lastDay)
        let f = none.marking(TrialToast.lastDay)
        #expect(f.twoDaysNoticeShown && f.lastDayNoticeShown)
        #expect(trialToast(2, flags: f) == nil)
    }

    // MARK: Free-mode reminders

    private func reminder(_ today: String, since: String? = "2026-01-01", step: Int = 0, lastShown: String? = nil,
                          on: Bool = true, lastCheck: String? = nil, afterCheck: Int? = 2,
                          entitlement: Entitlement = .free(.trialEnded)) -> FreeReminder? {
        let f = LicenceNoticeFlags(freeModeSince: since, freeReminderStep: step, lastReminderDay: lastShown, remindersOn: on)
        return LicenceNotices.freeReminderDue(entitlement: entitlement, flags: f, today: today, lastCheckDay: lastCheck,
                                              afterCheck: afterCheck)
    }

    @Test func reminderDayBoundaries() {
        #expect(reminder("2026-01-01") == nil)
        #expect(reminder("2026-01-03") == nil)  // day 2
        #expect(reminder("2026-01-04") == FreeReminder(step: 1, trigger: .afterCheck(mistakes: 2)))  // day 3
        #expect(reminder("2026-01-14", step: 1) == nil)  // day 13
        #expect(reminder("2026-01-15", step: 1)?.step == 2)  // day 14
        #expect(reminder("2026-02-14", step: 2) == nil)  // day 44
        let last = reminder("2026-02-15", step: 2)  // day 45
        #expect(last?.step == 3)
        #expect(last?.isLast == true)
        #expect(reminder("2026-01-15", step: 1)?.isLast == false)
        // Three ever.
        #expect(reminder("2027-01-01", step: 3) == nil)
    }

    @Test func reminderAcrossMonthAndYear() {
        #expect(reminder("2027-01-01", since: "2026-12-29")?.step == 1)
        #expect(reminder("2026-12-31", since: "2026-12-29") == nil)
    }

    @Test func skippedStepsShowOnlyTheLatest() {
        // The Mac was off for weeks: day 20 shows step 2; marking it settles step 1.
        let r = reminder("2026-01-21")
        #expect(r?.step == 2)
        let f = LicenceNoticeFlags(freeModeSince: "2026-01-01").marking(r!, today: "2026-01-21")
        #expect(f.freeReminderStep == 2)
        #expect(f.lastReminderDay == "2026-01-21")
        #expect(reminder("2026-01-22", step: f.freeReminderStep, lastShown: f.lastReminderDay) == nil)
        // A year later: only step 3.
        #expect(reminder("2027-01-01")?.step == 3)
    }

    @Test func oneReminderADay() {
        #expect(reminder("2026-01-15", step: 1, lastShown: "2026-01-15") == nil)
        #expect(reminder("2026-01-16", step: 1, lastShown: "2026-01-15")?.step == 2)
    }

    @Test func remindersOff() {
        #expect(reminder("2026-01-04", on: false) == nil)
        #expect(reminder("2026-01-10", on: false, afterCheck: nil) == nil)
    }

    @Test func neverAfterAKeyOrWhileLicensedOrInTrial() {
        #expect(reminder("2026-01-04", entitlement: .free(.revoked)) == nil)
        #expect(reminder("2026-01-04", entitlement: .free(.expired)) == nil)
        #expect(reminder("2026-01-04", entitlement: .licensed(info("K1"))) == nil)
        #expect(reminder("2026-01-04", entitlement: .trial(daysLeft: 3)) == nil)
        #expect(reminder("2026-01-10", afterCheck: nil, entitlement: .free(.revoked)) == nil)
    }

    @Test func noMistakesNoReminder() {
        #expect(reminder("2026-01-04", afterCheck: 0) == nil)
        #expect(reminder("2026-01-04", afterCheck: 1) == FreeReminder(step: 1, trigger: .afterCheck(mistakes: 1)))
    }

    @Test func fallbackWaitsForQuietDays() {
        // Step 1 is due on day 3; the fallback needs 3 more days and no check in the last 3.
        #expect(reminder("2026-01-04", afterCheck: nil) == nil)
        #expect(reminder("2026-01-06", afterCheck: nil) == nil)  // day 5
        #expect(reminder("2026-01-07", afterCheck: nil) == FreeReminder(step: 1, trigger: .fallback))  // day 6
        #expect(reminder("2026-01-07", lastCheck: nil, afterCheck: nil) != nil)
        #expect(reminder("2026-01-07", lastCheck: "2026-01-05", afterCheck: nil) == nil)  // checked 2 days ago
        #expect(reminder("2026-01-07", lastCheck: "2026-01-04", afterCheck: nil)?.trigger == .fallback)  // 3 days ago
        // Step 2 by fallback from day 17.
        #expect(reminder("2026-01-17", step: 1, lastCheck: "2026-01-02", afterCheck: nil) == nil)  // day 16
        #expect(reminder("2026-01-18", step: 1, lastCheck: "2026-01-02", afterCheck: nil)?.step == 2)  // day 17
    }

    @Test func clockTurnedBackBringsNothing() {
        // Today before the start of free mode (a clock turned back): nothing.
        #expect(reminder("2025-12-20") == nil)
        #expect(reminder("2025-12-20", afterCheck: nil) == nil)
        // A day before the one the last reminder was shown: nothing either.
        #expect(reminder("2026-01-10", step: 1, lastShown: "2026-01-20") == nil)
    }

    @Test func updateWhileAlreadyInFreeMode() {
        // No start day stored yet: nothing is due, and the start is set to today.
        #expect(reminder("2026-03-01", since: nil) == nil)
        #expect(LicenceNotices.freeModeStart(entitlement: .free(.trialEnded), flags: none, today: "2026-03-01") == "2026-03-01")
        #expect(LicenceNotices.freeModeStart(entitlement: .free(.trialEnded), flags: LicenceNoticeFlags(freeModeSince: "2026-01-01"),
                                             today: "2026-03-01") == nil)
        #expect(LicenceNotices.freeModeStart(entitlement: .free(.revoked), flags: none, today: "2026-03-01") == nil)
        #expect(LicenceNotices.freeModeStart(entitlement: .trial(daysLeft: 2), flags: none, today: "2026-03-01") == nil)
        // From then on, the full series.
        #expect(reminder("2026-03-04", since: "2026-03-01")?.step == 1)
    }

    @Test func buySources() {
        let base = URL(string: "https://meboki.com/api/checkout")!
        #expect(BuySource.reminder2.url(checkout: base).absoluteString == "https://meboki.com/api/checkout?source=reminder-2")
        #expect(BuySource.trialTwoDays.url(checkout: base).absoluteString.hasSuffix("?source=trial-2days"))
        #expect(BuySource.settings.url(checkout: URL(string: "https://x.test/c?a=1&source=old")!).absoluteString
                == "https://x.test/c?a=1&source=settings")
        #expect(FreeReminder(step: 1, trigger: .fallback).buySource == .reminder1)
        #expect(FreeReminder(step: 3, trigger: .fallback).buySource == .reminder3)
        #expect(TrialToast.lastDay.buySource == .trialLastDay)
        for s in BuySource.allCases { #expect(s.rawValue.range(of: "^[a-z0-9-]{1,32}$", options: .regularExpression) != nil) }
    }
}
