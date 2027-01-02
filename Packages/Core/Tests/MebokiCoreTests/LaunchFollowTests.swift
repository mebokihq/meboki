import Testing
@testable import MebokiCore

@Suite struct LaunchFollowTests {
    private func next(launched: Bool = true, registered: Bool = true, focusKnown: Bool = true,
                      elapsed: Double = 1) -> LaunchFollow.Step {
        LaunchFollow.next(launched: launched, registered: registered, focusKnown: focusKnown, elapsed: elapsed)
    }

    @Test func onlyPages() {
        #expect(LaunchFollow.applies(to: "com.apple.iWork.Pages"))
        for id in ["com.apple.iWork.Numbers", "com.apple.iWork.Keynote", "com.apple.TextEdit", "com.microsoft.Word",
                   "com.microsoft.teams2", "com.apple.mail", "com.apple.iWork.Pages.helper", "", nil] as [String?] {
            #expect(!LaunchFollow.applies(to: id))
        }
    }

    @Test func asksNothingWhileLaunching() {
        #expect(next(launched: false, registered: false, focusKnown: false) == .wait)
        #expect(next(launched: false) == .wait)
    }

    @Test func registersThenLooksThenStops() {
        #expect(next(registered: false, focusKnown: false) == .register)
        #expect(next(registered: false) == .register)
        #expect(next(focusKnown: false) == .look)
        #expect(next() == .stop)
    }

    @Test func givesUpAtTheLimit() {
        let late = LaunchFollow.limit
        #expect(next(launched: false, registered: false, focusKnown: false, elapsed: late) == .stop)
        #expect(next(registered: false, focusKnown: false, elapsed: late) == .stop)
        #expect(next(focusKnown: false, elapsed: late) == .stop)
        #expect(next(focusKnown: false, elapsed: late - 0.1) == .look)
    }
}
