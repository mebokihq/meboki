import Foundation

/// Cleans model output and rejects suspicious corrections (PLAN.md §2 step 7, `eval/guard.py`).
public enum PostFilter {
    public static let minSimilarity = 0.75

    /// Strips wrappers small models sometimes add: `<think>` blocks, a leading `<text>` / trailing `</text>`,
    /// and wrapping quotes. A wrapper is only removed if the user's own `input` doesn't have it, so quotes
    /// and tags the user typed survive. Inner whitespace and line breaks are kept.
    public static func clean(_ output: String, input: String) -> String {
        let inp = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var s = output.replacingOccurrences(of: "(?s)<think>.*?</think>", with: "", options: .regularExpression)
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("<text>"), !inp.hasPrefix("<text>") {
            s = String(s.dropFirst("<text>".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if s.hasSuffix("</text>"), !inp.hasSuffix("</text>") {
            s = String(s.dropLast("</text>".count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let quoted = { (t: String) in t.count >= 2 && t.first == "\"" && t.last == "\"" }
        if quoted(s), !quoted(inp) {
            s = String(s.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    /// Normalization used for comparisons only: curly quotes → straight, whitespace runs → one space.
    /// (`eval/bench.py` `norm` also strips edge tags and quotes; here `clean` does that first.)
    public static func normalize(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        t = t.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\u{2018}", with: "'")
            .replacingOccurrences(of: "\u{201C}", with: "\"")
            .replacingOccurrences(of: "\u{201D}", with: "\"")
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t
    }

    /// Case-insensitive similarity in 0...1 using Ratcliff/Obershelp matching, the algorithm behind
    /// Python's `difflib.SequenceMatcher.ratio()` (without autojunk), which `eval/guard.py` uses.
    /// The 0.75 threshold was tuned with that measure.
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = Array(a.lowercased().unicodeScalars), y = Array(b.lowercased().unicodeScalars)
        if x.isEmpty && y.isEmpty { return 1 }
        if x.isEmpty || y.isEmpty { return 0 }
        var matches = 0
        var queue = [(0, x.count, 0, y.count)]
        while let (alo, ahi, blo, bhi) = queue.popLast() {
            let (i, j, k) = longestMatch(x, y, alo, ahi, blo, bhi)
            guard k > 0 else { continue }
            matches += k
            if alo < i && blo < j { queue.append((alo, i, blo, j)) }
            if i + k < ahi && j + k < bhi { queue.append((i + k, ahi, j + k, bhi)) }
        }
        return 2.0 * Double(matches) / Double(x.count + y.count)
    }

    /// Longest common block in x[alo..<ahi], y[blo..<bhi]; ties go to the earliest in x, then in y (as difflib).
    static func longestMatch(_ x: [Unicode.Scalar], _ y: [Unicode.Scalar],
                             _ alo: Int, _ ahi: Int, _ blo: Int, _ bhi: Int) -> (Int, Int, Int) {
        var best = (alo, blo, 0)
        var prev = [Int](repeating: 0, count: bhi - blo + 1)
        var cur = prev
        for i in alo..<ahi {
            for j in blo..<bhi {
                let c = j - blo + 1
                if x[i] == y[j] {
                    cur[c] = prev[c - 1] + 1
                    if cur[c] > best.2 { best = (i - cur[c] + 1, j - cur[c] + 1, cur[c]) }
                } else {
                    cur[c] = 0
                }
            }
            swap(&prev, &cur)
        }
        return best
    }

    /// True when only capitalization or final sentence punctuation differs.
    public static func isStyleOnly(_ a: String, _ b: String) -> Bool {
        func key(_ s: String) -> String {
            s.replacingOccurrences(of: "[.!?]+$", with: "", options: .regularExpression)
                .lowercased().trimmingCharacters(in: .whitespaces)
        }
        return key(a) == key(b)
    }

    /// True when the only changes are the case of a sentence's first letter and a final ".", "!" or "?" added or
    /// removed: how a model tidies a chat line ("ok raga, alle 8 da me" → "Ok raga, alle 8 da me."). The style-only
    /// rule for German, Dutch, Italian and Spanish, where a case change inside a sentence ("Beim essen" → "Beim
    /// Essen", "15 Marzo" → "15 marzo") or a changed end mark ("zijn." → "zijn?") is a real fix.
    public static func isSentenceEdgeOnly(_ a: String, _ b: String) -> Bool {
        func split(_ s: String) -> (body: String, end: String) {
            let t = s.trimmingCharacters(in: .whitespaces)
            let end = String(t.reversed().prefix { ".!?".contains($0) }.reversed())
            var body = "", atStart = true, afterEnd = false
            for ch in t.dropLast(end.count) {
                if ch.isLetter {
                    body += atStart ? ch.lowercased() : String(ch)
                    atStart = false; afterEnd = false
                } else if ".!?…".contains(ch) {
                    body.append(ch); afterEnd = true; atStart = false
                } else if ch.isWhitespace {
                    body.append(ch); if afterEnd { atStart = true }
                } else if "¿¡\"«„“‘'(".contains(ch) {
                    body.append(ch)
                } else {
                    body.append(ch); atStart = false; afterEnd = false
                }
            }
            return (body, end)
        }
        let x = split(a), y = split(b)
        return x.body == y.body && (x.end == y.end || x.end.isEmpty || y.end.isEmpty)
    }

    public enum Verdict: Equatable, Sendable {
        case unchanged
        case rejected(reason: String)
        case corrected(String)
    }

    /// Decides whether `rawOutput` is an acceptable correction of `input`. `language`: the input's language
    /// (`LanguageDetector`). A reply that only changes capitalization or the final punctuation is dropped for
    /// English and unsure text (`isStyleOnly`). In other languages a case change is often the whole fix ("Beim
    /// essen" → "Beim Essen", "Marzo" → "marzo", "zijn." → "zijn?"), so only a reply that just tidies sentence
    /// starts and the final period is dropped there (`isSentenceEdgeOnly`). A reply the detector confidently puts in
    /// another supported language than the input's is rejected (languages/PLAN.md §4.3).
    public static func judge(input: String, rawOutput: String, ignoreStyleOnly: Bool = true,
                             language: TextLanguage = .unsure) -> Verdict {
        let out = clean(rawOutput, input: input)
        let ni = normalize(input), no = normalize(out)
        if no == ni { return .unchanged }
        if out.isEmpty { return .rejected(reason: "empty output") }
        if similarity(ni, no) < minSimilarity { return .rejected(reason: "output too different (translated, answered or dropped text)") }
        // A reply confidently in another of the checked languages (an obeyed "translate this", a Dutch sentence
        // turned German) is never a fix. Never on unsure: the input's language must be known, and so must the reply's.
        if TextLanguage.supported.contains(language) {
            let replyLanguage = LanguageDetector.language(ofChunk: out)
            if TextLanguage.supported.contains(replyLanguage), replyLanguage != language {
                return .rejected(reason: "reply in another language (\(replyLanguage.code) for \(language.code))")
            }
        }
        if ignoreStyleOnly {
            if language.usesEnglishFilters ? isStyleOnly(ni, no) : isSentenceEdgeOnly(ni, no) { return .unchanged }
        }
        return .corrected(out)
    }
}
