import Testing
@testable import MebokiCore

@Suite struct SecureInputRuleTests {
    private func access(_ r: inout SecureInputRule, app: Int32 = 2, on: Bool = true, switchOn: Bool = true,
                        cloud: Bool = false, category: AppCategory? = nil) -> SecureInputRule.Access {
        r.access(app: app, secureInputOn: on, switchOn: switchOn, usingCloud: cloud, category: category)
    }

    @Test func offReadsNothingWhileTheFlagIsOn() {
        var r = SecureInputRule(app: 1)
        r.activated(2, secureInputOn: true)
        #expect(access(&r, switchOn: false) == .blocked(.off))
        #expect(access(&r, on: false, switchOn: false) == .open)
    }

    @Test func aFlagLeftOnByAnotherAppIsBypassed() {
        var r = SecureInputRule(app: 1)
        r.activated(2, secureInputOn: true)
        #expect(access(&r) == .bypassed)
    }

    @Test func aFlagThatCameOnInThisAppBlocks() {
        var r = SecureInputRule(app: 1)
        r.activated(2, secureInputOn: false)
        #expect(access(&r) == .blocked(.cameOnHere))
        // A second report of the same app isn't a switch.
        r.activated(2, secureInputOn: true)
        #expect(access(&r) == .blocked(.cameOnHere))
        // Leaving and coming back is.
        r.activated(3, secureInputOn: true)
        r.activated(2, secureInputOn: true)
        #expect(access(&r) == .bypassed)
    }

    @Test func theExemptionEndsOnceTheFlagIsSeenOff() {
        var r = SecureInputRule(app: 1)
        r.activated(2, secureInputOn: true)
        r.observed(secureInputOn: false)
        #expect(access(&r) == .blocked(.cameOnHere))
    }

    @Test func theAppInFrontAtLaunchIsNotExempt() {
        var r = SecureInputRule(app: 2)
        #expect(access(&r) == .blocked(.cameOnHere))
    }

    @Test func anAppAskedAboutBeforeItsActivationCountsAsASwitch() {
        var r = SecureInputRule(app: 1)
        #expect(access(&r) == .bypassed)
        r.activated(2, secureInputOn: true)
        #expect(access(&r) == .bypassed)
    }

    @Test func cloudAndListedAppsAlwaysBlock() {
        var r = SecureInputRule(app: 1)
        r.activated(2, secureInputOn: true)
        #expect(access(&r, cloud: true) == .blocked(.cloud))
        for c in AppCategory.allCases { #expect(access(&r, category: c) == .blocked(.app)) }
        #expect(access(&r, on: false, cloud: true, category: .code) == .open)
    }
}
