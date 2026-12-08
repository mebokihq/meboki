import Foundation

/// The per-language word lists the post-filters use for German, Dutch, Italian and Spanish (languages/PLAN.md §4.2),
/// so a language is added as data, not as code. English keeps its own lists where they always were (`EditFilter.slang`,
/// `FixClassifier.grammarPairs`, `SerialComma.clauseStarts`). Each list is a starting point from the multilingual cases;
/// change one only together with an `eval/ml_report.py` run on the dev split.
struct LanguageData {
    /// Chat words and short forms the model spells out ("hab" → "habe", "cmq" → "comunque", "xq" → "porque"):
    /// written on purpose, like English "u" or "lmk" (`EditFilter.expandsSlang`).
    let slang: Set<String>
    /// Words a writer mixes up that are a letter or an accent apart: a change between them is grammar, not
    /// spelling (`FixClassifier.isGrammarPair`, Check for).
    let grammarPairs: [(String, String)]
    /// Word endings of inflection (case, number, gender, person, tense): the same stem with two of these is grammar
    /// (`FixClassifier.isInflection`).
    let endings: Set<String>
    /// The conjunctions that end a list: a serial comma before them is not used in these languages, so an added
    /// one is dropped (`SerialComma`, `EditFilter`).
    let conjunctions: Set<String>
    /// Words after such a conjunction that may start a new clause (where a comma can be right) or leave the
    /// item unclear: the comma then counts as no serial comma and its fix stays. Precision first.
    let clauseStarts: Set<String>

    static func of(_ language: TextLanguage) -> LanguageData? {
        switch language {
        case .german: return german
        case .dutch: return dutch
        case .italian: return italian
        case .spanish: return spanish
        default: return nil
        }
    }

    static let german = LanguageData(
        slang: [
            "hab", "habs", "gibts", "isses", "issn", "nen", "ne", "nem", "nix", "nich", "net", "grad", "gradn", "ff",
            "lg", "vg", "mfg", "kp", "hdl", "hdgdl", "wg", "bzw", "iwie", "iwas", "vllt", "vlt", "evtl", "jz", "jtz",
            "bissl", "ok", "okay", "kk", "thx", "lol", "omg", "gn8", "n8", "mom", "moin", "tschö", "sry", "ka", "gg",
            "nö", "nee", "jo", "joa", "jup", "gehts", "machts", "hats", "wars", "kannste", "haste", "biste",
            "willste", "weisste", "weißte", "aufm", "aufn", "fürn", "fürs", "ausm",
            // First person without its final -e, as people write in chat ("meld mich", "geh jetzt").
            "meld", "mach", "geh", "komm", "sag", "find", "denk", "glaub", "schreib", "ruf", "hol", "bring", "brauch",
            "schick", "frag", "bleib", "schau", "guck", "hoff", "wart",
        ],
        grammarPairs: [
            ("das", "dass"), ("seit", "seid"), ("wider", "wieder"), ("wird", "wirt"), ("den", "denn"), ("wen", "wenn"),
            ("ihr", "ihm"), ("ihn", "ihm"), ("mal", "mahl"), ("dem", "den"), ("der", "den"), ("die", "der"),
            ("das", "der"), ("das", "die"), ("ein", "eine"), ("ein", "einen"), ("wie", "als"), ("viel", "viele"),
            ("fiel", "viel"), ("wahr", "war"), ("end", "ent"), ("tot", "tod"),
        ],
        endings: ["", "e", "n", "m", "r", "s", "t", "en", "em", "er", "es", "st", "et", "te", "ten", "est", "ern"],
        conjunctions: ["und", "oder"],
        clauseStarts: [
            "ich", "du", "er", "sie", "es", "wir", "ihr", "man", "dann", "so", "auch", "nicht", "das", "dass", "der",
            "die", "den", "dem", "des", "ein", "eine", "einen", "einem", "einer", "ist", "sind", "war", "waren", "wird",
            "werden", "hat", "haben", "hatte", "kann", "können", "muss", "müssen", "soll", "will", "danach", "deshalb",
            "trotzdem", "jetzt", "heute", "morgen", "da", "dort", "hier", "wenn", "weil", "ob", "wie", "was", "wer",
            "mein", "meine", "dein", "deine", "sein", "seine", "unser", "unsere", "mir", "mich", "dir", "dich", "uns",
            "euch", "ihnen",
        ])

    static let dutch = LanguageData(
        slang: [
            "ff", "mss", "wss", "idd", "ofz", "gwn", "egt", "nvm", "ok", "oke", "okee", "kk", "lol", "tog", "nie", "zn",
            "mn", "m", "w8", "btw", "mvg", "gr", "grtz", "groetjes", "ipv", "evt", "iig", "ivm", "hvj", "k", "ma",
            "nx", "nix", "kheb", "kzal", "kga", "tis", "effe",
        ],
        grammarPairs: [
            ("word", "wordt"), ("gebeurd", "gebeurt"), ("hun", "zij"), ("hen", "hun"), ("als", "dan"), ("me", "mijn"),
            ("jou", "jouw"), ("word", "werd"), ("heb", "hebt"), ("ben", "bent"), ("vind", "vindt"), ("die", "dat"),
            ("de", "het"), ("wat", "dat"), ("hard", "hart"), ("antwoorde", "antwoordde"), ("beantwoord", "beantwoordt"),
            ("verbeterd", "verbetert"), ("houd", "houdt"), ("kost", "kostte"), ("zei", "zij"),
        ],
        endings: ["", "e", "en", "t", "d", "s", "te", "ten", "de", "den", "dt", "er", "ere", "st", "ste"],
        conjunctions: ["en", "of"],
        clauseStarts: [
            "ik", "jij", "je", "hij", "zij", "ze", "we", "wij", "jullie", "het", "er", "dan", "dus", "ook", "niet",
            "is", "zijn", "was", "waren", "wordt", "worden", "heeft", "hebben", "kan", "kunnen", "moet", "moeten", "de",
            "een", "die", "dat", "mijn", "ons", "onze", "nu", "daar", "hier", "toen", "als", "u", "men", "toch",
        ])

    static let italian = LanguageData(
        slang: [
            "cmq", "cmnq", "kmq", "xké", "xke", "xche", "xché", "xk", "nn", "qlc", "qlcs", "qls", "tvb", "tvtb", "sn",
            "cm", "dv", "ke", "k", "x", "nnt", "pk", "grz", "raga", "ok", "oki", "okk", "bn", "dp", "msg", "tt", "tnt",
            "risp", "anke", "nient", "xò", "xo", "cn", "kn", "sl", "kiss",
        ],
        grammarPairs: [
            ("a", "ha"), ("o", "ho"), ("e", "è"), ("anno", "hanno"), ("ce", "c'è"), ("da", "dà"), ("la", "là"),
            ("ne", "né"), ("se", "sé"), ("li", "lì"), ("po", "po'"), ("si", "sì"), ("di", "dì"), ("te", "tè"),
            ("gli", "li"), ("le", "gli"), ("ai", "hai"), ("qual", "qual'"), ("perché", "perchè"), ("il", "lo"),
            ("un", "uno"), ("una", "un"), ("lo", "la"),
        ],
        endings: ["", "a", "e", "i", "o", "he", "hi", "ono", "ano", "ato", "ata", "ati", "ate", "ito", "ita", "iti",
                  "ite", "uto", "uta", "uti", "ute", "iamo", "ete", "ava", "avo", "eva", "evo", "ò", "à", "ì", "è",
                  "sse", "ssi", "rei", "rebbe", "rebbero", "ssero", "ssimo"],
        conjunctions: ["e", "ed", "o", "od"],
        clauseStarts: [
            "io", "tu", "lui", "lei", "noi", "voi", "loro", "poi", "quindi", "anche", "non", "è", "sono", "era",
            "erano", "ha", "hanno", "ho", "abbiamo", "si", "ci", "mi", "ti", "il", "lo", "la", "i", "gli", "le", "un",
            "una", "uno", "che", "se", "quando", "mio", "mia", "ora", "adesso", "allora", "ma", "però",
        ])

    static let spanish = LanguageData(
        slang: [
            "xq", "pq", "q", "tb", "tmb", "porfa", "d", "k", "xfa", "xfavor", "finde", "tqm", "ntp", "bss", "bs", "bsos",
            "ok", "vale", "kk", "xd", "jaja", "jeje", "salu2", "toy", "ta", "pa", "ke", "qe", "tons", "nd", "ns", "msj",
            "dnd", "xo", "sq", "toi", "x", "bn", "mñn", "tmbn", "aki", "wey", "güey",
        ],
        grammarPairs: [
            ("ay", "hay"), ("hay", "ahí"), ("ay", "ahí"), ("echo", "hecho"), ("porque", "por qué"), ("porqué", "porque"),
            ("tu", "tú"), ("si", "sí"), ("el", "él"), ("mas", "más"), ("se", "sé"), ("de", "dé"), ("te", "té"),
            ("mi", "mí"), ("aun", "aún"), ("este", "esté"), ("esta", "está"), ("como", "cómo"), ("que", "qué"),
            ("cuando", "cuándo"), ("donde", "dónde"), ("quien", "quién"), ("valla", "vaya"), ("halla", "haya"),
            ("ves", "vez"), ("a", "ha"), ("e", "he"), ("o", "u"), ("y", "e"), ("haber", "a ver"), ("asta", "hasta"),
            ("hecho", "echo"), ("sino", "si no"), ("tubo", "tuvo"), ("callo", "cayó"),
        ],
        endings: ["", "a", "o", "as", "os", "s", "es", "n", "an", "en", "mos", "amos", "emos", "imos", "ron", "aron",
                  "ieron", "ó", "é", "ía", "ían", "aba", "aban", "ado", "ada", "ido", "ida", "ados", "adas", "idos",
                  "idas", "ara", "iera", "aran", "ieran", "ase", "iese", "e"],
        conjunctions: ["y", "e", "o", "u"],
        clauseStarts: [
            "yo", "tú", "él", "ella", "nosotros", "ellos", "ellas", "usted", "ustedes", "luego", "entonces", "también",
            "no", "es", "son", "era", "eran", "está", "están", "hay", "ha", "han", "he", "se", "me", "te", "le", "lo",
            "la", "los", "las", "el", "un", "una", "que", "si", "cuando", "mi", "mis", "su", "sus", "ahora", "después",
            "pero", "nos",
        ])
}
