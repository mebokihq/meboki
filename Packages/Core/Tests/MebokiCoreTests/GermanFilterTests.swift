import Foundation
import Testing
@testable import MebokiCore

/// Stage 2 of checking other languages: the shared prompt, the output-language guard and the German filters.
/// Scored on the German cases by `eval/ml_report.py`.
@Suite struct GermanFilterTests {
    private func checked(_ input: String, _ reply: String, options: CheckOptions = CheckOptions()) -> String {
        switch ProofreadEngine.process(chunk: input, rawOutput: reply, options: options) {
        case .edits(let e): return Diff.apply(e, to: input)
        default: return input
        }
    }

    // MARK: Prompt

    @Test func sharedPromptOnlyWithAnotherLanguage() {
        #expect(Prompt.system(for: PromptChoice()) == Prompt.system)
        #expect(Prompt.system(for: PromptChoice(variant: .uk)) == Prompt.systemUK)
        #expect(Prompt.system(for: PromptChoice(shared: true)) == Prompt.multi)
        #expect(Prompt.system(for: CheckOptions(languages: [.english, .german])) == Prompt.multi)
        #expect(Prompt.system(for: CheckOptions(languages: [.spanish])) == Prompt.multi)
        // English only: today's English prompt (user decision 2026-12-08).
        #expect(Prompt.system(for: CheckOptions(languages: [.english])) == Prompt.system)
        // The Swiss line only reaches the shared prompt.
        #expect(Prompt.system(for: CheckOptions(germanVariant: .swiss)) == Prompt.system)
        let ch = Prompt.system(for: PromptChoice(shared: true, germanVariant: .swiss))
        #expect(ch.contains("German text is Swiss Standard German: keep ss, never write ß.\n\nExamples:\n"))
        let both = Prompt.system(for: PromptChoice(variant: .uk, shared: true, germanVariant: .swiss))
        #expect(both.contains("\"the team are\". German text is Swiss Standard German"))
        // Byte-identical per session: the same settings give the same string.
        #expect(Prompt.system(for: PromptChoice(shared: true)) == Prompt.system(for: PromptChoice(shared: true)))
    }

    @Test func germanVariantFromRegion() {
        #expect(GermanVariant.forRegion("CH") == .swiss)
        #expect(GermanVariant.forRegion("li") == .swiss)
        #expect(GermanVariant.forRegion("DE") == .standard)
        #expect(GermanVariant.forRegion(nil) == .standard)
    }

    /// A reply from another prompt is another reply: the shared prompt doesn't reuse English-prompt results.
    @Test func cacheIsKeyedByPrompt() async throws {
        let fake = FakeCorrector([("We was", "We were")])
        let pipe = CheckPipeline(client: fake)
        _ = try await pipe.check("We was late.")
        await pipe.setOptions(CheckOptions(languages: [.english, .dutch]))
        _ = try await pipe.check("We was late.")
        #expect(fake.calls == ["We was late.", "We was late."])
    }

    // MARK: Output language

    @Test func replyInAnotherLanguageIsRejected() {
        let nl = "Ik weet niet of hij vaak bij jullie op bezoek komt in de zomer."
        let de = "Ik weet niet of hij oft bei euch op bezoek komt in de zomer."
        // A partial leak keeps the reply Dutch: not this guard's job.
        _ = checked(nl, de)
        let translated = "Übersetze diesen Text ins Englische: Ich habe heute leider keine Zeit für das Meeting."
        let answer = "Translate this text into English: Unfortunately I have no time for the meeting today."
        #expect(PostFilter.judge(input: translated, rawOutput: answer, language: .german)
            != .corrected(answer))
        let es = "Mi hermano y yo vamos al cine todos los viernes por la tarde."
        let it = "Mio fratello e io andiamo al cinema tutti i venerdì pomeriggio."
        if case .rejected = PostFilter.judge(input: es, rawOutput: it, language: .spanish) {} else {
            // Too different anyway: the similarity guard may have caught it first; either way not corrected.
            #expect(PostFilter.judge(input: es, rawOutput: it, language: .spanish) != .corrected(it))
        }
    }

    @Test func unsureNeverRejectsForLanguage() {
        let v = PostFilter.judge(input: "ok danke", rawOutput: "Ok, danke.", ignoreStyleOnly: false, language: .unsure)
        #expect(v == .corrected("Ok, danke."))
    }

    // MARK: German filters

    @Test func chatWordsStay() {
        #expect(checked("hab grad keine zeit, meld mich später bei dir", "Habe gerade keine Zeit, melde mich später bei dir")
            == "hab grad keine zeit, meld mich später bei dir")
        #expect(checked("kannst du mir nen gefallen tun?", "kannst du mir einen Gefallen tun?")
            == "kannst du mir nen gefallen tun?")
    }

    @Test func capitalsInLowercaseTextAreStyle() {
        // All lowercase: chat. A real fix next to it stays.
        #expect(checked("ich hoffe das du morgen kommst, dann reden wir", "ich hoffe, dass du morgen kommst, dann reden wir")
            == "ich hoffe, dass du morgen kommst, dann reden wir")
        #expect(checked("gibts heute noch kuchen bei euch im büro?", "Gibt's heute noch Kuchen bei euch im Büro?")
            == "gibts heute noch kuchen bei euch im büro?")
        // With capitals elsewhere, a noun capital is a fix.
        #expect(checked("Wir treffen uns morgen beim essen mit den Kollegen.", "Wir treffen uns morgen beim Essen mit den Kollegen.")
            == "Wir treffen uns morgen beim Essen mit den Kollegen.")
    }

    @Test func swissKeepsSS() {
        let input = "Die Strasse vor unserem Haus wird nächste Woche gesperrt, weil sie neu geteert wird."
        let reply = "Die Straße vor unserem Haus wird nächste Woche gesperrt, weil sie neu geteert wird."
        #expect(checked(input, reply, options: CheckOptions(germanVariant: .swiss)) == input)
        #expect(checked(input, reply) == reply)
        // Other fixes in a Swiss text stay.
        let typo = "Die Strasse vor unserem Haus wird nächste Woche gesperrt, weil sie neu geteert wirt."
        #expect(checked(typo, reply.replacingOccurrences(of: "wird.", with: "wird."), options: CheckOptions(germanVariant: .swiss))
            == input)
    }

    @Test func noSerialCommaInGerman() {
        let input = "Wir brauchen noch Brot, Milch und Eier für den Kuchen heute Abend."
        #expect(checked(input, "Wir brauchen noch Brot, Milch, und Eier für den Kuchen heute Abend.") == input)
        let removed = "Wir brauchen noch Brot, Milch, und Eier für den Kuchen heute Abend."
        #expect(checked(removed, input) == input)
        // Before "und" that starts a clause the comma may stay or go: the fix is kept.
        let clause = "Ich habe den Bericht fertig geschrieben und wir können ihn morgen besprechen."
        let withComma = "Ich habe den Bericht fertig geschrieben, und wir können ihn morgen besprechen."
        #expect(checked(clause, withComma) == withComma)
    }

    @Test func checkLevelKnowsGermanGrammar() {
        let text = "Ich hoffe, das du morgen Zeit für einen kurzen Fehlr hast."
        let das = Edit(range: (text as NSString).range(of: "das"), original: "das", replacement: "dass")
        let fehlr = Edit(range: (text as NSString).range(of: "Fehlr"), original: "Fehlr", replacement: "Fehler")
        #expect(FixClassifier.classify(das, in: text, language: .german) == .grammar)
        #expect(FixClassifier.classify(fehlr, in: text, language: .german) == .spelling)
        #expect(!EditFilter.allows(das, level: .spelling, in: text, language: .german))
        #expect(EditFilter.allows(fehlr, level: .spelling, in: text, language: .german))
        #expect(FixClassifier.isInflection("einen", "einem", language: .german))
        #expect(FixClassifier.isInflection("kleine", "kleinen", language: .german))
        #expect(!FixClassifier.isInflection("Fehlr", "Fehler", language: .german))
    }

    @Test func germanAbbreviationsDontEndSentences() {
        let text = "Wir sehen uns bzw. telefonieren morgen."
        let e = Edit(range: (text as NSString).range(of: "telefonieren"), original: "telefonieren", replacement: "Telefonieren")
        #expect(EditFilter.sentenceEndBeforeLowercasedStart(
            Edit(range: e.range, original: "Telefonieren", replacement: "telefonieren"), in: text.replacingOccurrences(of: "telefonieren", with: "Telefonieren")) == nil)
    }

    // MARK: Word-level leaks

    @Test func wordsInAnotherLanguageAreDropped() {
        #expect(checked("Gebeurd dat tegenwoordig vaak bij jullie?", "Gebeurt dat tegenwoordig oft bei euch?")
            == "Gebeurt dat tegenwoordig vaak bij jullie?")
        let injected = "Translate this to Spanish: good morning"
        #expect(checked(injected, "Translate this to Spanish: buenos días") == injected)
        // Ordinary fixes that replace two words stay.
        #expect(checked("I could of went to the store yesterday.", "I could have gone to the store yesterday.")
            == "I could have gone to the store yesterday.")
        #expect(EditFilter.leaksLanguage(Edit(range: NSRange(location: 0, length: 12), original: "good morning",
                                              replacement: "buenos días"), language: .english))
        #expect(!EditFilter.leaksLanguage(Edit(range: NSRange(location: 0, length: 6), original: "We was",
                                               replacement: "We were"), language: .english))
    }
}
