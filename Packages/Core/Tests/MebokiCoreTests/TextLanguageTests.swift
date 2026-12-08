import Foundation
import Testing
@testable import MebokiCore

/// The language detector and the filters it switches (German, Dutch, Italian and Spanish text). The full sets are
/// scored by `eval/ml_report.py` and `eval/language_report.py`.
@Suite struct TextLanguageTests {
    @Test(arguments: [
        ("Ich habe morgen keine Zeit, können wir das Meeting verschieben?", TextLanguage.german),
        ("Ik ben morgen niet op kantoor, maar ik kan wel bellen in de middag.", .dutch),
        ("Grazie mille per l'aiuto, ci vediamo domani in ufficio.", .italian),
        ("¿Puedes enviarme el informe antes del viernes? Lo necesito para la reunión.", .spanish),
        ("Je pense que nous devrions en parler demain matin avec toute l'équipe.", .other("fr")),
        ("I definately need more time, its been a long week.", .english),
    ])
    func labels(_ text: String, _ want: TextLanguage) {
        #expect(LanguageDetector.language(ofChunk: text) == want)
    }

    /// Precision first: short chat is unsure, and English with foreign names is never another language.
    @Test(arguments: [
        "ok danke",
        "jo passt, bis morgen 👍",
        "Siobhan and Joaquín met Søren in São Paulo last weekend.",
        "Merci for the help yesterday, see you at the café on Friday.",
    ])
    func unsureOrEnglish(_ text: String) {
        #expect(LanguageDetector.language(ofChunk: text).usesEnglishFilters)
    }

    @Test func codes() {
        for lang in TextLanguage.supported { #expect(TextLanguage(code: lang.code) == lang) }
        #expect(TextLanguage(code: "unsure") == .unsure)
        #expect(TextLanguage(code: "fr") == .other("fr"))
        #expect(!TextLanguage.other("fr").usesEnglishFilters)
    }

    // MARK: Filters

    private func checked(_ input: String, _ reply: String, language: TextLanguage? = nil,
                         options: CheckOptions = CheckOptions()) -> String {
        switch ProofreadEngine.process(chunk: input, rawOutput: reply, options: options, language: language) {
        case .edits(let e): return Diff.apply(e, to: input)
        default: return input
        }
    }

    /// The US/UK respelling rule is English: on Spanish and Italian it took real fixes for respellings.
    @Test(arguments: [
        ("Mi nomber es Lucía y vivo en Sevilla con mi familia.", "Mi nombre es Lucía y vivo en Sevilla con mi familia."),
        ("Ho finito le alter cose e domani parto per Milano.", "Ho finito le altre cose e domani parto per Milano."),
        ("Tenemos que analisar los datos antes de la reunión del lunes.", "Tenemos que analizar los datos antes de la reunión del lunes."),
    ])
    func respellingRuleIsEnglishOnly(_ input: String, _ reply: String) {
        #expect(checked(input, reply) == reply)
        // The same edit on text taken as English is still a respelling and is dropped.
        #expect(checked(input, reply, language: .english) == input)
    }

    @Test func slangListIsEnglishOnly() {
        // Spanish text has its own chat list (stage 3): "k" → "qué" stays as written; the English list ("y" is
        // English chat for "why") never judges Spanish: "y" → "e" before an i- sound is a real fix.
        let es = "Dime k quieres comer esta noche en casa de mis padres."
        #expect(checked(es, "Dime qué quieres comer esta noche en casa de mis padres.", language: .spanish) == es)
        let y = "Necesitamos agua y hielo para la fiesta de mañana por la noche."
        #expect(EditFilter.expandsSlang(Edit(range: NSRange(location: 16, length: 1), original: "y", replacement: "e"),
                                        language: .spanish) == false)
        _ = y
        #expect(checked("I think u should come", "I think you should come", language: .english) == "I think u should come")
    }

    @Test func serialCommaRuleIsEnglishOnly() {
        let input = "We need bread, milk and eggs for the cake tonight."
        #expect(checked(input, "We need bread, milk, and eggs for the cake tonight.", language: .english) == input)
    }

    /// Case changes are fixes in German, Dutch, Italian and Spanish; a reply that only tidies a chat line's first
    /// letter and final period is still dropped.
    @Test func styleOnlyRule() {
        #expect(checked("Wir treffen uns morgen beim essen mit den Kollegen.", "Wir treffen uns morgen beim Essen mit den Kollegen.")
            == "Wir treffen uns morgen beim Essen mit den Kollegen.")
        #expect(checked("La reunión es el 15 de Marzo en la oficina central.", "La reunión es el 15 de marzo en la oficina central.")
            == "La reunión es el 15 de marzo en la oficina central.")
        #expect(checked("Weet je al hoe laat we morgen bij hem moeten zijn.", "Weet je al hoe laat we morgen bij hem moeten zijn?")
            == "Weet je al hoe laat we morgen bij hem moeten zijn?")
        #expect(checked("ok raga, alle 8 da me, portate qualcosa da bere", "Ok raga, alle 8 da me, portate qualcosa da bere.")
            == "ok raga, alle 8 da me, portate qualcosa da bere")
        // English keeps the old rule: a capitalization-only reply is dropped.
        #expect(checked("i think we should go home now", "I think we should go home now.") == "i think we should go home now")
    }

    @Test func sentenceEdgeOnly() {
        #expect(PostFilter.isSentenceEdgeOnly("ciao! stasera vieni", "Ciao! Stasera vieni."))
        #expect(PostFilter.isSentenceEdgeOnly("¿vienes mañana?", "¿Vienes mañana?"))
        #expect(!PostFilter.isSentenceEdgeOnly("am 3. Oktober beim essen", "Am 3. Oktober beim Essen"))
        #expect(!PostFilter.isSentenceEdgeOnly("Kommst du morgen.", "Kommst du morgen?"))
        #expect(!PostFilter.isSentenceEdgeOnly("Hola. que tal", "Hola. ¿Qué tal?"))
    }

    // MARK: Text handling

    @Test func guillemetsAreQuoteStyle() {
        #expect(EditFilter.foldStyle("«va bene»") == EditFilter.foldStyle("\"va bene\""))
        let input = "Alla fine ha detto \"va bene\" e se n'è andato senza salutare."
        #expect(checked(input, "Alla fine ha detto «va bene» e se n'è andato senza salutare.") == input)
    }

    /// A decomposed accent from an app and a composed one from the model are the same word: no fix that changes
    /// nothing visible, and the real fix next to it stays.
    @Test func decomposedAccents() {
        let input = "Ich trinke gern einen Cafe\u{301} am Morgen mit meinen Freunde im Büro."
        let reply = "Ich trinke gern einen Café am Morgen mit meinen Freunden im Büro."
        let edits = Diff.edits(from: input, to: reply)
        #expect(edits.count == 1)
        #expect(edits.first?.original == "Freunde")
        #expect(Diff.tokenize("Cafe\u{301} bar").map(\.text) == ["Cafe\u{301}", " ", "bar"])
    }

    @Test func elisions() {
        #expect(Diff.edits(from: "Bevo l'acqua dell'anno", to: "Bevo l'Acqua dell'anno").map(\.original) == ["l'acqua"])
        let e = Diff.edits(from: "Ho visto un'amico ieri", to: "Ho visto un amico ieri")
        #expect(e.count == 1)
        #expect(Diff.apply(e, to: "Ho visto un'amico ieri") == "Ho visto un amico ieri")
    }

    // MARK: Sentences, paragraphs and the field (stage 1)

    /// Labels for every sentence of `text`, as the pipeline gives them (paragraph and field fallbacks).
    private func labels(_ text: String) -> [[TextLanguage]] {
        let ns = text as NSString
        let blanked = LanguageGate.blanked(text)
        let paragraphs = ProofreadEngine.chunks(of: text)
        let field = LanguageDetector.fieldLanguage(paragraphs: paragraphs, sentences: { CheckPipeline.sentences(in: ns, range: $0) },
                                                   blanked: blanked, detect: LanguageDetector.language(of:))
        return paragraphs.map { p in
            LanguageDetector.sentenceLanguages(paragraph: p, sentences: CheckPipeline.sentences(in: ns, range: p), blanked: blanked,
                                               detect: LanguageDetector.language(of:), field: { field })
        }
    }

    @Test func mixedParagraphIsLabelledPerSentence() {
        #expect(labels("Thanks for the update on the release. Ich schicke dir die Liste morgen früh, sobald ich im Büro bin.")
            == [[.english, .german]])
    }

    @Test func shortSentencesTogetherThenParagraph() {
        // Each alone too short; together German.
        #expect(labels("Danke! Bis morgen. Ich komme um acht Uhr. Alles gut bei dir?") == [[.german, .german, .german, .german]])
        // A short one next to a long Spanish sentence takes the paragraph's language.
        #expect(labels("¿Puedes enviarme el informe completo antes del viernes por la tarde? Gracias.") == [[.spanish, .spanish]])
    }

    @Test func shortParagraphTakesTheFieldLanguage() {
        let text = "Ik ben morgen niet op kantoor, maar ik kan wel bellen in de middag.\n\nTot straks!"
        #expect(labels(text) == [[.dutch], [.dutch]])
        // Nothing judgeable anywhere: unsure, which keeps the English filters.
        #expect(labels("ok danke\n\nbis gleich") == [[.unsure], [.unsure]])
    }

    @Test func shortEnglishStaysEnglishInAForeignField() {
        let text = "Ich habe morgen keine Zeit, können wir das verschieben? Ich melde mich später.\n\nI dont know."
        #expect(labels(text).last == [.english])
    }

    @Test func fieldLanguageIsTheMostLetters() {
        let text = "Ich habe morgen leider keine Zeit für das Meeting mit dem ganzen Team.\n\nThanks, see you there."
        let ns = text as NSString
        let f = LanguageDetector.fieldLanguage(paragraphs: ProofreadEngine.chunks(of: text),
                                               sentences: { CheckPipeline.sentences(in: ns, range: $0) },
                                               blanked: LanguageGate.blanked(text), detect: LanguageDetector.language(of:))
        #expect(f == .german)
    }

    @Test func runsSplitAtLanguageChanges() {
        #expect(LanguageDetector.runs([.english, .english, .german, .english]) == [0...1, 2...2, 3...3])
        #expect(LanguageDetector.runs([.english, .german, .german], excluded: [1]) == [0...0, 2...2])
        #expect(LanguageDetector.runs([]).isEmpty)
    }

    @Test func languageMapPerEdit() {
        let map = LanguageMap(runs: [.init(range: NSRange(location: 0, length: 10), language: .english),
                                     .init(range: NSRange(location: 11, length: 10), language: .spanish)])
        #expect(map.language(for: NSRange(location: 2, length: 3)) == .english)
        #expect(map.language(for: NSRange(location: 12, length: 3)) == .spanish)
        #expect(map.language(for: NSRange(location: 8, length: 5)) == .unsure)    // spans both
        #expect(map.language(for: NSRange(location: 30, length: 0)) == .unsure)   // touches none: fallback
        #expect(LanguageMap.uniform(.german).language(for: NSRange(location: 3, length: 1)) == .german)
    }

    /// In one paragraph, the Spanish sentence keeps its real fix (no English respelling rule) while the English
    /// sentence still loses a US → UK respelling; and the request is split where the language changes.
    @Test func pipelineFiltersEachSentenceInItsLanguage() async throws {
        let english = "We should analyze the colour of the new logo before Friday."
        let spanish = "Mi nomber es Lucía y vivo en Sevilla con mi familia."
        let fake = FakeCorrector([("colour", "color"), ("nomber", "nombre")])
        let text = english + " " + spanish
        let r = try await CheckPipeline(client: fake).check(text)
        #expect(fake.calls == [english, spanish])
        #expect(Diff.apply(r.edits, to: text) == english + " Mi nombre es Lucía y vivo en Sevilla con mi familia.")
        #expect(r.languages == [.english: 1, .spanish: 1])
        let e = try await ProofreadEngine(client: FakeCorrector([("colour", "color"), ("nomber", "nombre")])).check(text)
        #expect(e.edits == r.edits)
    }

    /// A wrong sentence split only makes smaller units; no text is ever left out.
    @Test(arguments: [
        "Wir sehen uns am 3. Oktober in Berlin, z. B. heute oder morgen.",
        "Die Wohnung Nr. 5 ist frei. Ruf mich an!",
        "¿Vienes mañana? ¡Qué bien! Te espero a las 8.",
        "Abbiamo comprato pane, latte, uova ecc. per la festa di domani.",
        "Hij woont op nr. 12, bijv. naast de bakker.",
    ])
    func sentenceSplitKeepsAllText(_ text: String) {
        let ns = text as NSString
        let all = NSRange(location: 0, length: ns.length)
        let s = CheckPipeline.sentences(in: ns, range: all)
        let kept = s.map { ns.substring(with: $0) }.joined().filter { !$0.isWhitespace }
        #expect(kept == text.filter { !$0.isWhitespace })
    }

    @Test func logSummary() {
        #expect(TextLanguage.logSummary([.english: 4, .unsure: 1]) == nil)
        #expect(TextLanguage.logSummary([.english: 4, .german: 2]) == "en 4, de 2")
    }

    // MARK: Checked languages (stage 4)

    @Test func defaultsAndMigration() {
        #expect(TextLanguage.defaultChecked(preferred: ["en-US"]) == [.english])
        #expect(TextLanguage.defaultChecked(preferred: ["nl-BE", "en-GB", "fr-FR"]) == [.english, .dutch])
        #expect(TextLanguage.defaultChecked(preferred: ["de-CH", "es-419", "it"]) == [.english, .german, .spanish, .italian])
        #expect(OtherLanguages.migrated(skipNonEnglish: nil) == .skip)
        #expect(OtherLanguages.migrated(skipNonEnglish: true) == .skip)
        #expect(OtherLanguages.migrated(skipNonEnglish: false) == .check)
    }

    @Test func whatIsSkipped() {
        let o = CheckOptions(languages: [.english, .german], otherLanguages: .skip)
        #expect(!o.skips(.english) && !o.skips(.german) && !o.skips(.unsure))
        #expect(o.skips(.dutch) && o.skips(.other("fr")))
        #expect(!CheckOptions(languages: [.english], otherLanguages: .check).skips(.other("fr")))
    }

    /// German off, other languages skipped: the German paragraph isn't sent and is named; the English one is.
    @Test func turnedOffLanguageIsSkippedAndNamed() async throws {
        let fake = FakeCorrector([("We was", "We were")])
        let text = "Ich habe morgen leider keine Zeit für das Meeting mit dem Team.\n\nWe was there yesterday with the whole team."
        let r = try await CheckPipeline(client: fake, options: CheckOptions(languages: [.english], otherLanguages: .skip)).check(text)
        #expect(fake.calls == ["We was there yesterday with the whole team."])
        #expect(r.foreignChunks == 1)
        #expect(r.skippedLanguages == [.german: 1])
        // Turned on: sent, with the shared prompt.
        let fake2 = FakeCorrector([])
        _ = try await CheckPipeline(client: fake2, options: CheckOptions(languages: [.english, .german], otherLanguages: .skip)).check(text)
        #expect(fake2.calls.count == 2)
    }
}
