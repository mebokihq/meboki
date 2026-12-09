import Foundation
import Testing
@testable import MebokiCore

/// Stage 3 of checking other languages: Dutch, Italian and Spanish filter data (`LanguageData`). Scored on the
/// cases by `eval/ml_report.py`.
@Suite struct OtherLanguageFilterTests {
    private func checked(_ input: String, _ reply: String, options: CheckOptions = CheckOptions()) -> String {
        switch ProofreadEngine.process(chunk: input, rawOutput: reply, options: options) {
        case .edits(let e): return Diff.apply(e, to: input)
        default: return input
        }
    }

    @Test(arguments: [
        ("We hebben nog brood, melk en eieren nodig voor de taart van vanavond.",
         "We hebben nog brood, melk, en eieren nodig voor de taart van vanavond."),
        ("Abbiamo comprato pane, latte e uova per la festa di domani sera.",
         "Abbiamo comprato pane, latte, e uova per la festa di domani sera."),
        ("Tenemos que comprar pan, leche y huevos para la cena de esta noche.",
         "Tenemos que comprar pan, leche, y huevos para la cena de esta noche."),
    ])
    func noSerialComma(_ input: String, _ reply: String) {
        #expect(checked(input, reply) == input)
    }

    @Test func chatWordsStay() {
        let nl = "ff checken of je vanavond nog komt, idd wss later"
        #expect(checked(nl, "Even checken of je vanavond nog komt, inderdaad waarschijnlijk later.") == nl)
        let it = "cmq nn ti preoccupare, ci vediamo domani sera da luca"
        #expect(checked(it, "Comunque non ti preoccupare, ci vediamo domani sera da Luca.") == it)
        let es = "xq no vienes a la fiesta del finde con nosotros?"
        // The ¿ comes with the spelled-out word, so it goes with it.
        #expect(checked(es, "¿Por qué no vienes a la fiesta del fin de semana con nosotros?") == es)
    }

    @Test func checkLevelKnowsEachLanguage() {
        func level(_ text: String, _ o: String, _ r: String, _ l: TextLanguage) -> FixCategory {
            FixClassifier.classify(Edit(range: (text as NSString).range(of: o), original: o, replacement: r), in: text, language: l)
        }
        #expect(level("Hij word morgen opgehaald door zijn vader.", "word", "wordt", .dutch) == .grammar)
        #expect(level("Hij heeft een niewe fiets gekocht.", "niewe", "nieuwe", .dutch) == .spelling)
        #expect(level("Lei a ragione, come sempre.", "a", "ha", .italian) == .grammar)
        #expect(level("Ho visto una ragazza bello ieri.", "bello", "bella", .italian) == .grammar)
        #expect(level("Ya he echo la cena para todos.", "echo", "hecho", .spanish) == .grammar)
        #expect(level("Ellos tenía mucho trabajo ayer.", "tenía", "tenían", .spanish) == .grammar)
        #expect(level("Tengo que estudiar para el exámen.", "exámen", "examen", .spanish) == .spelling)
    }

    @Test func casualModeLeavesInvertedMarks() {
        let input = "que hora es? llego tarde hoy, lo siento mucho"
        let reply = "¿Qué hora es? Llego tarde hoy, lo siento mucho."
        // Casual: no ¿ added, no capitals, no final period; the accent fix stays.
        #expect(checked(input, reply, options: CheckOptions(casual: true)) == "qué hora es? llego tarde hoy, lo siento mucho")
    }

    /// Hand test 2026-12-08: Gemma 4 E4B respelled "Grüße" as Swiss "Grüsse" with German spelling Germany. Only a
    /// "ß" with a vowel after it is kept; old spellings after a short vowel ("daß", "muß") still get fixed.
    @Test func sharpSStaysInGermany() {
        let gruesse = "Liebe Grüße an alle in Berlin! Wir sehen uns nächste Woche in der Straße am Park."
        #expect(checked(gruesse, "Liebe Grüsse an alle in Berlin! Wir sehen uns nächste Woche in der Strasse am Park.") == gruesse)
        let old = "Ich glaube, daß er morgen früh los muß, sonst wird es zu spät für den Zug."
        #expect(checked(old, "Ich glaube, dass er morgen früh los muss, sonst wird es zu spät für den Zug.")
                == "Ich glaube, dass er morgen früh los muss, sonst wird es zu spät für den Zug.")
        // Switzerland: ss is right, the respelling into ss stays (and ss → ß is dropped by the Swiss rule).
        let swiss = CheckOptions(germanVariant: .swiss)
        #expect(checked(gruesse, "Liebe Grüsse an alle in Berlin! Wir sehen uns nächste Woche in der Strasse am Park.", options: swiss)
                == "Liebe Grüsse an alle in Berlin! Wir sehen uns nächste Woche in der Strasse am Park.")
    }

    /// Hand test 2026-12-08: the optional comma between two main clauses joined by "und" was removed. A comma
    /// before "und" with no new subject after it is wrong, and its removal stays a fix.
    @Test func mainClauseCommaBeforeUnd() {
        let optional = "Wir nehmen Brot, Käse und Obst mit, und am Abend grillen wir am Ufer."
        #expect(checked(optional, "Wir nehmen Brot, Käse und Obst mit und am Abend grillen wir am Ufer.") == optional)
        let oder = "Kommst du heute Abend mit ins Kino, oder bleibst du lieber zu Hause?"
        #expect(checked(oder, "Kommst du heute Abend mit ins Kino oder bleibst du lieber zu Hause?") == oder)
        let wrong = "Er kam gestern sehr spät nach Hause, und ging sofort ins Bett."
        #expect(checked(wrong, "Er kam gestern sehr spät nach Hause und ging sofort ins Bett.")
                == "Er kam gestern sehr spät nach Hause und ging sofort ins Bett.")
    }
}
