import Foundation
#if canImport(NaturalLanguage)
import NaturalLanguage
#endif

/// The language of one piece of checked text, as far as `LanguageDetector` can tell. It never reaches the model
/// (every text gets the same prompt); it only decides which post-filters run on the reply: the English-only ones
/// (US/UK respellings, British collective nouns, the English serial-comma shape, English chat slang, the
/// style-only rule) run on English and on text the detector isn't sure about, so unsure text keeps the behaviour it
/// had before languages were told apart.
public enum TextLanguage: Hashable, Sendable {
    case english, german, dutch, italian, spanish
    /// Confidently another language (a BCP 47 code such as "fr").
    case other(String)
    /// Too short, mixed, or the recognizer isn't sure.
    case unsure

    /// The languages with their own rules, in a fixed order.
    public static let supported: [TextLanguage] = [.english, .german, .dutch, .italian, .spanish]

    /// From a code: "en", "de", "nl", "it", "es"; "unsure" or an empty code is `.unsure`; anything else `.other`.
    public init(code: String) {
        switch code.lowercased() {
        case "en": self = .english
        case "de": self = .german
        case "nl": self = .dutch
        case "it": self = .italian
        case "es": self = .spanish
        case "", "unsure": self = .unsure
        default: self = .other(code)
        }
    }

    public var code: String {
        switch self {
        case .english: return "en"
        case .german: return "de"
        case .dutch: return "nl"
        case .italian: return "it"
        case .spanish: return "es"
        case .other(let c): return c
        case .unsure: return "unsure"
        }
    }

    /// The language's name in the interface language ("German", "Deutsch", "French"), for messages.
    public var displayName: String {
        Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// True when the English-only post-filters run on this text: English, and text the detector isn't sure about.
    public var usesEnglishFilters: Bool { self == .english || self == .unsure }

    /// For the log: sentence counts by language ("en 12, de 3, unsure 1"), language codes only, never text. Nil
    /// when every sentence is English or unsure, so English-only checks log nothing new.
    public static func logSummary(_ counts: [TextLanguage: Int], always: Bool = false) -> String? {
        guard !counts.isEmpty, always || counts.keys.contains(where: { !$0.usesEnglishFilters }) else { return nil }
        return counts.sorted { ($1.value, $0.key.code) < ($0.value, $1.key.code) }
            .map { "\($0.key.code) \($0.value)" }.joined(separator: ", ")
    }
}

/// Tells which language a text is in (`TextLanguage`), precision first: a label only when the recognizer is sure,
/// `.unsure` otherwise. Uses `NLLanguageRecognizer` (on device, no network). Pass text with code and links blanked
/// out (`LanguageGate.blanked(_:)`).
///
/// - Fewer than `LanguageGate.minLetters` letters: unsure (short chat fools the recognizer).
/// - Two distinct English function words (`LanguageGate.englishMarkers`): English, whatever the recognizer says.
/// - A supported language at `minConfidence` or more, with every other supported language at `maxRunnerUp` or
///   less, English at `maxEnglish` or less, and not one English function word: that language (Dutch and German,
///   Spanish and Italian lean on each other; "Siobhan and Joaquín met Søren in São Paulo last weekend." reads as
///   Dutch, "Acknowledgements lists Sparkle (MIT)." as German at 93% with English at 1.7%).
/// - Another language by the language gate's own rule (`LanguageGate.foreignLanguage`: 95%, English at most 1%):
///   `.other`.
/// - Anything else: unsure.
///
/// Thresholds tuned 2026-12-08 on the dev split of `eval/ml_cases.jsonl` (`eval/language_tune.py`): any minimum from
/// 0.60 to 0.90 labels 98–100% of the judgeable German, Dutch, Italian and Spanish inputs right with no English text
/// labelled; 0.90 keeps the most margin. The English cap (`maxEnglish`) came from English docs fragments with no
/// function word: German, Dutch, Italian and Spanish inputs never give English more than 0.5%, so it costs nothing.
/// Requiring a function word of the labelled language instead cost 4–9% of them. Recognizer hints for the supported
/// languages added confusions (Catalan, Afrikaans) and gained nothing, so none are set.
///
/// In a field, language is decided per run of sentences (`sentenceLanguages`): long sentences alone, short ones
/// together, then the paragraph, then the field's main language (`fieldLanguage`).
public enum LanguageDetector {
    public static let minConfidence = 0.90
    public static let maxRunnerUp = 0.10
    public static let maxEnglish = 0.005

    public static func language(of text: String) -> TextLanguage {
        guard LanguageGate.judgeable(text) else { return .unsure }
        if LanguageGate.hasEnglishMarkers(text) { return .english }
        #if canImport(NaturalLanguage)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        let guesses = recognizer.languageHypotheses(withMaximum: 10)
        guard let top = guesses.max(by: { $0.value < $1.value }) else { return .unsure }
        let label = TextLanguage(code: top.key.rawValue)
        if label == .english { return top.value >= minConfidence ? .english : .unsure }
        if LanguageGate.englishMarkerCount(text, upTo: 1) > 0 { return .unsure }
        if TextLanguage.supported.contains(label) {
            guard top.value >= minConfidence else { return .unsure }
            let runnerUp = guesses.filter { $0.key != top.key && TextLanguage.supported.contains(TextLanguage(code: $0.key.rawValue)) }
                .map(\.value).max() ?? 0
            return runnerUp <= maxRunnerUp && (guesses[.english] ?? 0) <= maxEnglish ? label : .unsure
        }
        if let code = LanguageGate.foreignLanguage(text) {
            let other = TextLanguage(code: code)
            return TextLanguage.supported.contains(other) ? .unsure : other
        }
        return .unsure
        #else
        return .unsure
        #endif
    }

    /// The recognizer's best guess for `text` and its probability, however short the text (no letter minimum, no
    /// other rule): for words inside an edit (`EditFilter.leaksLanguage`).
    public static func topGuess(_ text: String) -> (TextLanguage, Double)? {
        #if canImport(NaturalLanguage)
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let top = recognizer.languageHypotheses(withMaximum: 1).first else { return nil }
        return (TextLanguage(code: top.key.rawValue), top.value)
        #else
        return nil
        #endif
    }

    /// The recognizer's top 10 guesses for `text` (code → probability). `hints`: equal prior weights for the
    /// supported languages. For tuning (`eval/filter --hypotheses`).
    public static func hypotheses(_ text: String, hints: Bool = false) -> [String: Double] {
        #if canImport(NaturalLanguage)
        let recognizer = NLLanguageRecognizer()
        if hints {
            recognizer.languageHints = Dictionary(uniqueKeysWithValues: TextLanguage.supported.map {
                (NLLanguage(rawValue: $0.code), 0.2)
            })
        }
        recognizer.processString(text)
        return Dictionary(uniqueKeysWithValues: recognizer.languageHypotheses(withMaximum: 10).map { ($0.key.rawValue, $0.value) })
        #else
        return [:]
        #endif
    }

    /// The language of `text` after code, links and identifiers are blanked out (`LanguageGate.blanked`).
    /// `protected`: extra ranges to blank, relative to `text` (code blocks found on the whole field).
    public static func language(ofChunk text: String, protected: [NSRange] = []) -> TextLanguage {
        language(of: LanguageGate.blanked(text, extra: protected) as String)
    }

    // MARK: Sentences, paragraphs, field (languages/PLAN §2.2)

    /// The language of each sentence of one paragraph. `blanked`: the whole text through `LanguageGate.blanked`;
    /// `sentences`: the paragraph's sentence ranges in it (`CheckPipeline.sentences`); `detect` labels one blanked
    /// text (the pipeline passes a cached `language(of:)`); `field` gives the field's language, asked only when
    /// needed.
    ///
    /// 1. A sentence long enough to judge (`LanguageGate.judgeable`) is judged on its own.
    /// 2. The short ones are judged together; when even together too short, they are English if they lean English
    ///    (`LanguageGate.leansEnglish`: an English function word, or English as the recognizer's best guess).
    /// 3. A sentence still unsure takes the paragraph's language; a paragraph that is too short or unsure takes the
    ///    field's (`fieldLanguage`). Nothing judgeable anywhere: unsure, which runs today's (English) filters.
    public static func sentenceLanguages(paragraph: NSRange, sentences: [NSRange], blanked: NSString,
                                         detect: (String) -> TextLanguage, field: () -> TextLanguage,
                                         leansEnglish: (String) -> Bool = LanguageGate.leansEnglish) -> [TextLanguage] {
        var out = [TextLanguage](repeating: .unsure, count: sentences.count)
        var short: [Int] = []
        for (i, r) in sentences.enumerated() {
            let s = blanked.substring(with: r)
            if LanguageGate.judgeable(s) { out[i] = detect(s) } else { short.append(i) }
        }
        if !short.isEmpty {
            let together = short.map { blanked.substring(with: sentences[$0]) }.joined(separator: " ")
            if LanguageGate.judgeable(together) {
                let l = detect(together)
                for i in short { out[i] = l }
            } else if leansEnglish(together) {
                // Too short to judge but leaning English ("I dont know." in a German field): English, as the
                // language gate keeps it, so English never loses its filters to a neighbour.
                for i in short { out[i] = .english }
            }
        }
        guard out.contains(.unsure) else { return out }
        var paragraphLanguage = sentences.count > 1 ? detect(blanked.substring(with: paragraph)) : out[0]
        if paragraphLanguage == .unsure { paragraphLanguage = field() }
        return out.map { $0 == .unsure ? paragraphLanguage : $0 }
    }

    /// The language most of the field's judged text is in, by letters: every sentence long enough to judge, in
    /// every paragraph. Unsure when none is labelled.
    public static func fieldLanguage(paragraphs: [NSRange], sentences: (NSRange) -> [NSRange], blanked: NSString,
                                     detect: (String) -> TextLanguage) -> TextLanguage {
        var letters: [TextLanguage: Int] = [:]
        for p in paragraphs {
            for r in sentences(p) {
                let s = blanked.substring(with: r)
                guard LanguageGate.judgeable(s) else { continue }
                let l = detect(s)
                guard l != .unsure else { continue }
                letters[l, default: 0] += s.unicodeScalars.filter { CharacterSet.letters.contains($0) }.count
            }
        }
        return letters.max { ($0.value, $1.key.code) < ($1.value, $0.key.code) }?.key ?? .unsure
    }

    /// Runs of neighbouring sentences with the same language, leaving out the sentences in `excluded` (text the
    /// language gate skips): one request each, so a language switch inside a paragraph splits the request.
    public static func runs(_ languages: [TextLanguage], excluded: Set<Int> = []) -> [ClosedRange<Int>] {
        var out: [ClosedRange<Int>] = []
        for i in languages.indices where !excluded.contains(i) {
            if let last = out.last, last.upperBound == i - 1, languages[last.upperBound] == languages[i] {
                out[out.count - 1] = last.lowerBound...i
            } else {
                out.append(i...i)
            }
        }
        return out
    }
}

/// The language of each part of a checked text (sentence runs, UTF-16 ranges relative to that text), so each edit is
/// filtered by the language of the text it changes (`EditFilter.apply`).
public struct LanguageMap: Sendable, Equatable {
    public struct Run: Sendable, Equatable {
        public var range: NSRange
        public var language: TextLanguage
        public init(range: NSRange, language: TextLanguage) {
            self.range = range
            self.language = language
        }
    }

    public var runs: [Run]
    /// For an edit no run touches.
    public var fallback: TextLanguage

    public init(runs: [Run] = [], fallback: TextLanguage = .unsure) {
        self.runs = runs
        self.fallback = fallback
    }

    /// One language for the whole text.
    public static func uniform(_ language: TextLanguage) -> LanguageMap { LanguageMap(fallback: language) }

    /// The language of the text `range` changes: the runs it touches (an insertion touches the runs at its
    /// position), when they agree; unsure when it spans two languages; `fallback` when it touches none.
    public func language(for range: NSRange) -> TextLanguage {
        var found: Set<TextLanguage> = []
        for r in runs {
            let touches = range.length == 0
                ? r.range.location <= range.location && range.location <= NSMaxRange(r.range)
                : NSIntersectionRange(r.range, range).length > 0
            if touches { found.insert(r.language) }
        }
        if found.isEmpty { return fallback }
        return found.count == 1 ? found.first! : .unsure
    }
}
