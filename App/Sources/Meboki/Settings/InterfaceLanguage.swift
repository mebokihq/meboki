import AppKit

/// Settings › Appearance › Interface language: the language of Meboki's own text (menus, popups, Settings).
/// The checked languages are separate (Settings › Writing › Languages). macOS reads the app's `AppleLanguages` default once at launch, so a change
/// shows after a restart; "System language" removes the default and follows macOS (System Settings › General ›
/// Language & Region, also its per-app list). Translations: `App/Localization/<lang>.lproj`,
/// checked with `Scripts/check-strings.py`.
enum InterfaceLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case german = "de"

    var id: String { rawValue }

    /// Languages name themselves, so someone who can't read the current one still finds theirs.
    var title: String {
        switch self {
        case .system: String(localized: "System language")
        case .english: "English"
        case .german: "Deutsch"
        }
    }

    private static let key = "AppleLanguages"

    /// The stored choice: the app's own `AppleLanguages`, not the system list `UserDefaults` falls back to.
    static var chosen: InterfaceLanguage {
        guard let id = Bundle.main.bundleIdentifier,
              let first = (UserDefaults.standard.persistentDomain(forName: id)?[key] as? [String])?.first
        else { return .system }
        return allCases.first { $0 != .system && first.hasPrefix($0.rawValue) } ?? .system
    }

    static func choose(_ language: InterfaceLanguage) {
        if language == .system {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: key)
        }
    }

    /// The language the running app shows ("en", "de").
    static var shown: String { Bundle.main.preferredLocalizations.first ?? "en" }

    /// The language a launch with `language` would show: the first of the user's languages the app has.
    static func wouldShow(_ language: InterfaceLanguage) -> String {
        if language != .system { return language.rawValue }
        // The system list itself: `Locale.preferredLanguages` still holds this process's launch choice.
        let system = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?[key] as? [String]
        return Bundle.preferredLocalizations(from: Bundle.main.localizations,
                                             forPreferences: system ?? Locale.preferredLanguages).first ?? "en"
    }

    /// Quits and opens the app again once this process has gone, so the new language applies.
    static func restart() {
        let pid = ProcessInfo.processInfo.processIdentifier
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"",
                          Bundle.main.bundlePath]
        do {
            try task.run()
        } catch {
            Log.write("restart for language failed: \(error)")
            return
        }
        NSApp.terminate(nil)
    }
}
