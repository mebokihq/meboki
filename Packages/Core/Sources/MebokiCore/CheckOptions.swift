import Foundation

/// English variant (design_code.md §8.2). Picks the session's system prompt (`Prompt.system(for:)`).
/// Respellings between variants are dropped with either variant (`SpellingVariant`).
public enum EnglishVariant: String, CaseIterable, Sendable {
    case us = "US", uk = "UK", ca = "CA"
}

/// German spelling (languages/PLAN.md §2.5): Germany and Austria, or Switzerland (Swiss Standard German writes ss,
/// never ß). Switzerland adds a line to the shared prompt and drops a fix that only turns ss into ß.
public enum GermanVariant: String, CaseIterable, Sendable {
    case standard = "DE", swiss = "CH"

    /// The default for a Mac in `region` (an ISO region code): Switzerland and Liechtenstein write Swiss German.
    public static func forRegion(_ region: String?) -> GermanVariant {
        ["CH", "LI"].contains(region?.uppercased() ?? "") ? .swiss : .standard
    }
}

/// What picks the session's system prompt (`Prompt.system(for:)`): the English variant, the shared prompt for
/// all languages (`shared`, behind the hidden `checkLanguagesBeta` switch until it ships) and, with it, the German
/// variant. Also the sentence cache's prompt key.
public struct PromptChoice: Hashable, Sendable {
    public var variant: EnglishVariant
    public var shared: Bool
    public var germanVariant: GermanVariant

    public init(variant: EnglishVariant = .us, shared: Bool = false, germanVariant: GermanVariant = .standard) {
        self.variant = variant
        self.shared = shared
        self.germanVariant = germanVariant
    }
}

/// What happens to text in a language that isn't checked: one Meboki doesn't support (French, Polish…) or one
/// the user turned off (Settings › Writing › "Other languages", languages/PLAN.md §2.5, decision D3).
public enum OtherLanguages: String, CaseIterable, Sendable {
    /// Never sent to the model; fixes inside it dropped. Default for new installs.
    case skip
    /// Sent like any text (with the English prompt when only English is on): what Meboki did before.
    case check

    /// From the old "Skip text that isn't English" switch (decision D3): never touched (nil) or on → skip; turned
    /// off on purpose → check, as that user had it.
    public static func migrated(skipNonEnglish: Bool?) -> OtherLanguages {
        skipNonEnglish == false ? .check : .skip
    }
}

extension TextLanguage {
    /// The languages checked on a fresh install (decision D11): English, plus each of German, Dutch, Italian,
    /// Spanish in the Mac's preferred languages ("de-CH", "nl-BE", "es-419" count).
    public static func defaultChecked(preferred: [String]) -> Set<TextLanguage> {
        var out: Set<TextLanguage> = [.english]
        for p in preferred {
            let l = TextLanguage(code: String(p.prefix { $0 != "-" && $0 != "_" }))
            if supported.contains(l) { out.insert(l) }
        }
        return out
    }
}

/// How much the check fixes (design_code.md §8.2 "Check for"). Applied by `EditFilter.allows` to the
/// classified edits, so the prompt (and its cache) stays the same for every level.
public enum CheckLevel: String, CaseIterable, Sendable {
    /// Typos, capitalization, repeated words, and apostrophes missing inside a word ("dont" → "don't").
    case spelling
    /// Spelling plus grammar and apostrophe fixes. Drops edits that only add or remove commas, periods,
    /// dashes and similar punctuation.
    case grammar
    /// Everything the model fixes (the benchmarked behavior).
    case full
}

/// Settings that change a check. Only `prompt` (English variant, shared prompt, German variant) reaches the model
/// (`Prompt.system(for:)`, fixed for a session); the rest are post-filters on the edits (`EditFilter`), so the
/// prompt cache survives per-app changes such as Casual.
public struct CheckOptions: Sendable, Equatable {
    public var variant: EnglishVariant
    public var level: CheckLevel
    /// Casual mode (chat apps, or an app set to Casual): keeps the writer's lowercase starts and
    /// missing final periods.
    public var casual: Bool
    /// Drop edits that touch URLs, emails, @mentions, #tags, `code`, paths, identifiers, emoji and
    /// non-Latin words (`ProtectedTokens`).
    public var protectTokens: Bool
    /// The serial (Oxford) comma before the "and" or "or" that ends a list of three or more. Off: an edit
    /// that only adds one is dropped; on: an edit that only removes one is dropped (`EditFilter`).
    /// Settings › Writing › "Oxford comma", default off.
    public var oxfordComma: Bool
    /// The languages the user checks (Settings › Writing › Languages): English and any of German, Dutch,
    /// Italian, Spanish. A sentence `LanguageDetector` puts in a language not listed here follows `otherLanguages`.
    public var languages: Set<TextLanguage>
    /// Text in a language that isn't checked: skipped (never sent, `Result.skippedLanguages`) or checked anyway.
    /// Text the detector is unsure about is always checked.
    public var otherLanguages: OtherLanguages
    /// A sentence with many changes that belong together is one "Rewrite" fix (`RewriteDetector`).
    public var groupRewrites: Bool
    /// The shared prompt for all languages (`Prompt.multi`) instead of the English one: on when any language
    /// besides English is checked (user decision 2026-12-08: English-only users keep the English prompt).
    public var sharedPrompt: Bool { languages.contains { $0 != .english } }
    /// German spelling: with `.swiss`, a fix that only turns ss into ß is dropped on German text, and the shared
    /// prompt says so.
    public var germanVariant: GermanVariant

    /// What picks the system prompt.
    public var prompt: PromptChoice {
        PromptChoice(variant: variant, shared: sharedPrompt, germanVariant: sharedPrompt ? germanVariant : .standard)
    }

    public init(variant: EnglishVariant = .us, level: CheckLevel = .full, casual: Bool = false, protectTokens: Bool = true,
                oxfordComma: Bool = false, languages: Set<TextLanguage> = [.english],
                otherLanguages: OtherLanguages = .check, groupRewrites: Bool = true,
                germanVariant: GermanVariant = .standard) {
        self.languages = languages
        self.otherLanguages = otherLanguages
        self.germanVariant = germanVariant
        self.oxfordComma = oxfordComma
        self.groupRewrites = groupRewrites
        self.variant = variant
        self.level = level
        self.casual = casual
        self.protectTokens = protectTokens
    }

    /// True when text in `language` is never sent and its fixes are dropped: a language not checked, with
    /// "Other languages: Skip". Never for unsure text.
    public func skips(_ language: TextLanguage) -> Bool {
        language != .unsure && otherLanguages == .skip && !languages.contains(language)
    }

}
