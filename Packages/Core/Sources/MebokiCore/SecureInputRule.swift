import Foundation

/// Whether text may be read while macOS Secure Input is on.
///
/// Secure Input is one system-wide flag. A password field turns it on, and some apps (1Password is known for it) leave
/// it on afterwards. By default nothing is read while it's on, whichever app set it. With "Keep checking when password
/// protection is stuck" on, a flag that was already on when the user switched to an app is taken as left over from
/// another app; one that came on while the user was in the app is taken as that app's own.
///
/// macOS names a process for the flag, but often the wrong one, so the rule goes by time instead.
public struct SecureInputRule: Sendable, Equatable {
    /// Why nothing is read.
    public enum Block: Sendable, Equatable {
        /// The switch is off.
        case off
        /// A cloud model checks the text: a misread password would leave the Mac.
        case cloud
        /// A terminal, code editor, password manager or remote desktop (`AppRules`), whatever mode it's set to.
        case app
        /// The flag came on while the user was in this app.
        case cameOnHere
        /// The app's rule passed, but the focused element didn't prove to be an ordinary text field.
        case unconfirmedField
    }

    public enum Access: Sendable, Equatable {
        /// Secure Input is off.
        case open
        /// It's on, taken as left over: only fields confirmed as ordinary text are read.
        case bypassed
        case blocked(Block)
    }

    private var app: Int32?
    private var leftOver = false

    /// `app` is frontmost when Meboki starts: nobody saw whether its flag was on before.
    public init(app: Int32? = nil) {
        self.app = app
    }

    /// `app` came to the front. A repeated report of the same app changes nothing: the app may have turned the flag
    /// on itself in between.
    public mutating func activated(_ app: Int32, secureInputOn: Bool) {
        guard app != self.app else {
            observed(secureInputOn: secureInputOn)
            return
        }
        self.app = app
        leftOver = secureInputOn
    }

    /// The flag's state now. Once it is seen off, the next time it comes on belongs to the app in front.
    public mutating func observed(secureInputOn: Bool) {
        if !secureInputOn { leftOver = false }
    }

    public mutating func access(app: Int32, secureInputOn: Bool, switchOn: Bool, usingCloud: Bool,
                                category: AppCategory?) -> Access {
        activated(app, secureInputOn: secureInputOn)
        guard secureInputOn else { return .open }
        guard switchOn else { return .blocked(.off) }
        if category != nil { return .blocked(.app) }
        if usingCloud { return .blocked(.cloud) }
        return leftOver ? .bypassed : .blocked(.cameOnHere)
    }
}
