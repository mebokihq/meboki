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

    /// True when the English-only post-filters run on this text: English, and text the detector isn't sure about.
    public var usesEnglishFilters: Bool { self == .english || self == .unsure }
}

/// Tells which language a text is in (`TextLanguage`), precision first: a label only when the recognizer is sure,
/// `.unsure` otherwise. Uses `NLLanguageRecognizer` (on device, no network). Pass text with code and links blanked
/// out (`LanguageGate.blanked(_:)`).
///
/// - Fewer than `LanguageGate.minLetters` letters: unsure (short chat fools the recognizer).
/// - Two distinct English function words (`LanguageGate.englishMarkers`): English, whatever the recognizer says.
/// - A supported language at `minConfidence` or more, with every other supported language at `maxRunnerUp` or
///   less, and not one English function word: that language (Dutch and German, Spanish and Italian lean on each
///   other; "Siobhan and Joaquín met Søren in São Paulo last weekend." reads as Dutch to the recognizer).
/// - Another language by the language gate's own rule (`LanguageGate.foreignLanguage`: 95%, English at most 1%):
///   `.other`.
/// - Anything else: unsure.
public enum LanguageDetector {
    public static let minConfidence = 0.90
    public static let maxRunnerUp = 0.05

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
            return runnerUp <= maxRunnerUp ? label : .unsure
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

    /// The language of `text` after code, links and identifiers are blanked out (`LanguageGate.blanked`).
    /// `protected`: extra ranges to blank, relative to `text` (code blocks found on the whole field).
    public static func language(ofChunk text: String, protected: [NSRange] = []) -> TextLanguage {
        language(of: LanguageGate.blanked(text, extra: protected) as String)
    }
}
