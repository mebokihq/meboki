import Foundation

/// What the automatic check does when Pages comes to the front while it is still launching: following it can fail
/// then, and no later app activation tries again, so the document stayed unwatched until the user switched apps
/// (reproduced 2027-01-01, 3 of 3 cold launches). The tracker looks again every `interval` until Pages is
/// followed and its focus is known, for at most `limit`. Pages only: every other app is followed once, as before.
public enum LaunchFollow {
    public static let interval: TimeInterval = 0.5
    public static let limit: TimeInterval = 30

    public enum Step: Equatable {
        /// Still launching: ask the app nothing, its answers would only time out.
        case wait
        /// Ask for focus changes again.
        case register
        /// Followed, but no usable focus yet: look at the focused element again.
        case look
        case stop
    }

    public static func applies(to bundleID: String?) -> Bool { bundleID == "com.apple.iWork.Pages" }

    /// `focusKnown`: an element has focus and its content is exposed (not a canvas still waiting to be woken).
    public static func next(launched: Bool, registered: Bool, focusKnown: Bool, elapsed: TimeInterval) -> Step {
        if elapsed >= limit { return .stop }
        if !launched { return .wait }
        if !registered { return .register }
        return focusKnown ? .stop : .look
    }
}
