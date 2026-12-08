import MebokiCore
import SwiftUI

/// Settings › Writing (design_code.md §8.2). Languages: which languages are checked (German, Dutch, Italian and
/// Spanish in beta, languages/PLAN.md §2.5, §7.1) and what happens to text in other languages; any language besides
/// English switches the session to the shared prompt. English variant and German spelling pick the prompt's
/// variant lines. Check for, Casual mode, Oxford comma and Protect are post-filters in Core (`CheckOptions`,
/// `EditFilter`, stage 9, eval in PLAN.md §2). Each check reads them, so a change applies to the next check.
/// Explain each fix is UI-only. All free, in trial and free mode (decision D4).
struct WritingPane: View {
    @ObservedObject var settings: AppSettings

    /// Each language in its own name (data, not translated), and whether it's in beta.
    private static let languageRows: [(TextLanguage, String, Bool)] = [
        (.english, "English", false), (.german, "Deutsch", true), (.dutch, "Nederlands", true),
        (.italian, "Italiano", true), (.spanish, "Español", true),
    ]

    /// A language's switch. The last language that's on can't be turned off.
    private func binding(_ language: TextLanguage) -> Binding<Bool> {
        Binding(get: { settings.checkedLanguages.contains(language) },
                set: { on in
                    if on { settings.checkedLanguages.insert(language) }
                    else if settings.checkedLanguages.count > 1 { settings.checkedLanguages.remove(language) }
                })
    }

    private var betaLanguageOn: Bool { settings.checkedLanguages.contains { $0 != .english } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            FreeModeBanner()
            SettingsGroupHeader("Languages", first: true)
            SettingsGroup {
                ForEach(Array(Self.languageRows.enumerated()), id: \.offset) { i, row in
                    let (language, name, beta) = row
                    if i > 0 { SettingsDivider() }
                    SettingsRow {
                        HStack(spacing: 8) {
                            Text(verbatim: name).font(.system(size: 13, weight: .medium)).foregroundStyle(DS.text)
                            if beta { Pill("Beta") }
                        }
                    } control: {
                        SettingsSwitch(isOn: binding(language), label: name)
                            .disabled(settings.checkedLanguages == [language])
                    }
                }
                SettingsDivider()
                SettingsRow("Other languages", subtitle: "Text in a language that isn't turned on") {
                    DSSegmented(selection: $settings.otherLanguages,
                                options: [(.skip, String(localized: "Skip")), (.check, String(localized: "Check anyway"))])
                }
            }
            if betaLanguageOn {
                SettingsFootnote(symbol: "info.circle",
                                 text: "Beta: German, Dutch, Italian and Spanish are checked less accurately than English.")
            }

            SettingsGroupHeader("Spelling and grammar")
            SettingsGroup {
                if settings.checkedLanguages.contains(.english) {
                    SettingsRow("English variant", subtitle: "Keeps “colour” or “color” the way you write it") {
                        DSSegmented(selection: $settings.englishVariant,
                                    options: EnglishVariant.allCases.map { ($0, $0.rawValue) })
                    }
                    SettingsDivider()
                }
                if settings.checkedLanguages.contains(.german) {
                    SettingsRow("German spelling", subtitle: "Switzerland keeps “ss” and never writes “ß”") {
                        DSSegmented(selection: $settings.germanVariant,
                                    options: [(.standard, String(localized: "Germany, Austria")),
                                              (.swiss, String(localized: "Switzerland"))])
                    }
                    SettingsDivider()
                }
                SettingsRow("Check for") {
                    DSSegmented(selection: $settings.checkLevel, options: CheckLevel.allCases.map { ($0, $0.title) })
                        .licenceLocked(.checkFor, caption: false)
                }
            }

            SettingsGroupHeader("Style")
            SettingsGroup {
                SettingsRow("Casual mode in chat apps", subtitle: "Leaves lowercase starts and missing periods alone") {
                    SettingsSwitch(isOn: $settings.casualMode, label: "Casual mode in chat apps")
                        .licenceLocked(.casualMode)
                }
                SettingsDivider()
                SettingsRow("Oxford comma", subtitle: "Suggests a comma before the last “and” in a list (English only)") {
                    SettingsSwitch(isOn: $settings.oxfordComma, label: "Oxford comma")
                }
                SettingsDivider()
                SettingsRow("Protect names, code and links", subtitle: "Never rewrites @mentions, `code` or URLs") {
                    SettingsSwitch(isOn: $settings.protectTokens, label: "Protect names, code and links")
                }
                SettingsDivider()
                SettingsRow("Explain each fix", subtitle: "Shows a one-line reason in the popup") {
                    SettingsSwitch(isOn: $settings.explainFixes, label: "Explain each fix")
                }
            }
        }
    }
}
