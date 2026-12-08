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
        // "ok" is English chat slang; on Spanish text "k" → "que" is not judged by the English list.
        let es = "Dime k quieres comer esta noche en casa de mis padres."
        #expect(checked(es, "Dime qué quieres comer esta noche en casa de mis padres.", language: .spanish)
            == "Dime qué quieres comer esta noche en casa de mis padres.")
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
}
