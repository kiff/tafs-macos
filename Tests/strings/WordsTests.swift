import Foundation

/// The shared words at the pin, as `scripts/shared.sh fetch` leaves them.
private let folder = URL(fileURLWithPath: ".shared/app/strings")

private func words(_ language: String) throws -> Words { try Words(language: language, folder: folder) }

let wordsTests: [Test] = [
    Test("every shipped language is read, with English's keys") {
        let shipped = try Words.shipped(folder: folder)
        // The 40 kiff/tafs ships at the pin, as `languages.json` says, the first ones among them.
        try expect(shipped.count >= 40, "40 or more shipped languages, got \(shipped.count)")
        try expect(Set(["en", "de", "fr", "es", "it", "pt", "nl", "pl", "ja", "ko", "pt-BR", "zh-Hant"]).isSubset(of: Set(shipped)), "the first ones shipped")
        let english = Set(try words("en").lines.keys)
        try expect(english.count > 1000, "more than 1000 keys, got \(english.count)")
        for language in shipped {
            try expectEqual(Set(try words(language).lines.keys), english)
        }
    },
    Test("a line is its language's, by the same key") {
        try expectEqual(try words("en")("home.overview.title"), "Overview")
        try expect(try words("pl")("home.loading") != words("en")("home.loading"), "Polish")
    },
    Test("a value goes in by name, and a name with no value stays") {
        let en = try words("en")
        try expectEqual(en("home.not_fully_removed", ["name": "Refunds"]), "Refunds isn't fully removed yet.")
        try expectEqual(en("home.not_fully_removed"), "{name} isn't fully removed yet.")
    },
    Test("a value that holds braces is not filled again") {
        let line = Words(language: "en", lines: ["a.b": .text("{one} and {two}")])
        try expectEqual(line("a.b", ["one": "{two}", "two": "2"]), "{two} and 2")
    },
    Test("a possessive follows the language's rule") {
        try expectEqual(Words.possessive("Rae", language: "en"), "Rae's")
        try expectEqual(Words.possessive("Refunds", language: "en"), "Refunds'")
        try expectEqual(Words.possessive("Klaus", language: "de"), "Klaus'")
        try expectEqual(Words.possessive("Rae", language: "de"), "Raes")
        try expectEqual(Words.possessive("Rae", language: "fr"), "Rae")
        try expectEqual(try words("en")("card.issue_prompt", ["taf": "Refunds"]), "Issue Refunds' Card")
    },
    Test("\"this\" before a name follows the language's rule, both ways") {
        let french = ["Mac", "PC", "PC Windows", "appareil", "iPad", "écran", "hôte"].map { Words.demonstrative($0, language: "fr") }
        try expectEqual(french, ["ce Mac", "ce PC", "ce PC Windows", "cet appareil", "cet iPad", "cet écran", "cet hôte"])
        try expectEqual(Words.demonstrative("Mac", language: "fr", capital: true), "Ce Mac")
        try expectEqual(Words.demonstrative("appareil", language: "fr", capital: true), "Cet appareil")
        try expectEqual(Words.demonstrative("Mac", language: "en"), "Mac")
        try expectEqual(Words.demonstrative("", language: "fr", capital: true), "")
        let line = Words(language: "fr", lines: ["a.b": .text("Alertes sur {device|this}"), "a.c": .text("{device|This} est ajouté."),
                                                 "a.d": .text("Sur {device|that}")])
        try expectEqual(line("a.b", ["device": "Mac"]), "Alertes sur ce Mac")
        try expectEqual(line("a.c", ["device": "appareil"]), "Cet appareil est ajouté.")
        // A form this app doesn't know stays as written, for the test below to catch.
        try expectEqual(line("a.d", ["device": "Mac"]), "Sur {device|that}")
    },
    Test("the \"this\" rule is the pinned generator's THIS table, letter by letter") {
        // Copied from the shared generate.py's THIS table: once the pin carries it, each language's letters and words must be
        // this app's, so the copy can't drift. Before the pin carries it, no line may use the form.
        let source = (try? String(contentsOf: folder.appendingPathComponent("generate.py"), encoding: .utf8)) ?? ""
        let table = try NSRegularExpression(pattern: #"^THIS = \{(.*)\}\s*$"#, options: .anchorsMatchLines)
        guard let match = table.firstMatch(in: source, range: NSRange(source.startIndex..., in: source)),
              let range = Range(match.range(at: 1), in: source) else {
            for language in try Words.shipped(folder: folder) {
                for (key, line) in try words(language).lines {
                    let texts: [String]
                    switch line {
                    case .text(let text): texts = [text]
                    case .forms(let forms): texts = Array(forms.values)
                    }
                    try expect(!texts.contains { $0.contains("|this}") || $0.contains("|This}") },
                               "\(language) \(key) uses |this before the pin has its rule")
                }
            }
            return
        }
        let rules = String(source[range])
        let rule = try NSRegularExpression(pattern: #""(\w+)": \("([^"]*)", "([^"]*)", "([^"]*)"\)"#)
        let found = rule.matches(in: rules, range: NSRange(rules.startIndex..., in: rules))
        try expect(!found.isEmpty, "the pinned THIS table has a rule")
        for m in found {
            func part(_ i: Int) -> String { Range(m.range(at: i), in: rules).map { String(rules[$0]) } ?? "" }
            let (language, starts, before, other) = (part(1), part(2), part(3), part(4))
            for letter in "abcdefghijklmnopqrstuvwxyzàâäçéèêëîïôöùûüœæ" + starts {
                let name = "\(letter)x"
                try expectEqual(Words.demonstrative(name, language: language), (starts.contains(letter) ? before : other) + name)
            }
        }
    },
    Test("every line at the pin fills, in every language, with no brace left") {
        let placeholder = try NSRegularExpression(pattern: #"\{([a-z][a-z0-9_]*)(\|[^}]*)?\}"#)
        func names(_ text: String) -> [String] {
            placeholder.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
                Range($0.range(at: 1), in: text).map { String(text[$0]) }
            }
        }
        for language in try Words.shipped(folder: folder) {
            let book = try words(language)
            for (key, line) in book.lines {
                switch line {
                case .text(let text):
                    let values = Dictionary(names(text).map { ($0, "Mac") }, uniquingKeysWith: { first, _ in first })
                    let filled = book(key, values)
                    try expect(!filled.contains("{"), "\(language) \(key) left a brace: \(filled)")
                case .forms(let forms):
                    let values = Dictionary(forms.values.flatMap(names).filter { $0 != "count" }.map { ($0, "Mac") },
                                            uniquingKeysWith: { first, _ in first })
                    for n in 0...25 {
                        let filled = book.count(key, n, values)
                        try expect(!filled.contains("{"), "\(language) \(key) (\(n)) left a brace: \(filled)")
                    }
                }
            }
        }
    },
    Test("a number takes its language's plural form") {
        let cases: [(String, [Int: String])] = [
            ("en", [0: "other", 1: "one", 2: "other"]),
            ("de", [1: "one", 5: "other"]),
            ("nl", [1: "one", 0: "other"]),
            ("fr", [0: "one", 1: "one", 2: "other", 1_000_000: "many"]),
            ("pt", [0: "one", 1: "one", 2: "other", 2_000_000: "many"]),
            ("es", [0: "other", 1: "one", 1_000_000: "many"]),
            ("it", [1: "one", 3: "other", 1_000_000: "many"]),
            ("pl", [1: "one", 2: "few", 4: "few", 5: "many", 12: "many", 14: "many", 22: "few", 25: "many", 0: "many"]),
            ("cs", [1: "one", 2: "few", 4: "few", 5: "other", 22: "other"]),
            ("sk", [1: "one", 3: "few", 0: "other"]),
            ("hr", [1: "one", 21: "one", 11: "other", 2: "few", 24: "few", 12: "other", 5: "other"]),
            ("lt", [1: "one", 21: "one", 11: "other", 2: "few", 9: "few", 19: "other", 10: "other"]),
            ("lv", [0: "zero", 10: "zero", 11: "zero", 1: "one", 21: "one", 2: "other"]),
            ("sl", [1: "one", 101: "one", 2: "two", 3: "few", 4: "few", 5: "other", 11: "other"]),
            ("ro", [1: "one", 0: "few", 2: "few", 19: "few", 20: "other", 101: "few", 120: "other"]),
            ("ar", [0: "zero", 1: "one", 2: "two", 3: "few", 10: "few", 11: "many", 99: "many", 100: "other", 103: "few"]),
            ("ja", [1: "other"]), ("zh-Hant", [1: "other"]), ("th", [1: "other"]), ("vi", [1: "other"]), ("id", [1: "other"]),
            ("tr", [1: "one", 2: "other"]), ("hu", [1: "one", 2: "other"]), ("bg", [1: "one"]), ("et", [1: "one"]),
            ("pt-BR", [0: "one", 1: "one", 2: "other"]),
            ("he", [1: "one", 2: "two", 3: "other", 10: "other", 20: "other"]),
            ("hy", [0: "one", 1: "one", 2: "other"]), ("bn", [0: "one", 1: "one", 2: "other"]),
            ("sr-Latn", [1: "one", 21: "one", 11: "other", 3: "few", 13: "other"]),
            ("mk", [1: "one", 21: "one", 11: "other", 2: "other"]),
            ("ca", [1: "one", 2: "other", 1_000_000: "other"]),
            ("km", [1: "other"]), ("lo", [1: "other"]),
            ("tk", [0: "other", 1: "one", 2: "other"]), ("hi", [0: "one", 1: "one", 2: "other"]), ("ur", [0: "other", 1: "one", 2: "other"]),
            ("ru", [1: "one", 21: "one", 11: "many", 2: "few", 12: "many", 5: "many"]),
        ]
        for (language, forms) in cases {
            for (n, form) in forms {
                try expectEqual("\(language) \(n): \(Plural.form(n, language: language))", "\(language) \(n): \(form)")
            }
        }
    },
    Test("every form a number takes is one kiff/tafs's generator lists for its language, in every offered language") {
        // `generate.py`'s PLURALS: the forms each language's whole numbers take, beside "other".
        let generator = try String(contentsOf: folder.appendingPathComponent("generate.py"))
        guard let start = generator.range(of: "PLURALS = {"), let end = generator[start.upperBound...].range(of: "}") else {
            throw Failure(description: "no PLURALS in generate.py")
        }
        let table = try NSRegularExpression(pattern: #""([a-z]+)": \[([^\]]*)\]"#)
        let text = String(generator[start.upperBound..<end.lowerBound])
        var plurals: [String: Set<String>] = [:]
        for match in table.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            let language = String(text[Range(match.range(at: 1), in: text)!])
            let forms = text[Range(match.range(at: 2), in: text)!].split(separator: ",")
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" ")) }.filter { !$0.isEmpty }
            plurals[language] = Set(forms + ["other"])
        }
        for language in try Words.shipped(folder: folder) {
            let base = String(language.split(separator: "-")[0])
            guard let forms = plurals[base] else { throw Failure(description: "\(language) has no PLURALS entry") }
            for n in 0...1_200 {
                let form = Plural.form(n, language: language)
                try expect(forms.contains(form) || form == "many" && Set(["fr", "es", "it", "pt"]).contains(base),
                           "\(language) \(n) is \(form), not one of \(forms.sorted())")
            }
            // And each form the generator lists is reached by some whole number.
            let reached = Set((0...1_200).map { Plural.form($0, language: language) })
            try expect(forms.subtracting(["other"]).isSubset(of: reached), "\(language) never reaches \(forms.subtracting(reached).sorted())")
        }
    },
    Test("Arabic, Hebrew and Urdu are shipped, with every line, and written right to left") {
        let shipped = try Words.shipped(folder: folder)
        try expect(shipped.contains("ar") && shipped.contains("he") && shipped.contains("ur"), "ar, he and ur shipped")
        let english = Set(try words("en").lines.keys)
        for language in ["ar", "he", "ur"] {
            let book = try words(language)
            try expect(book.isRightToLeft, "\(language) right to left")
            try expectEqual(Set(book.lines.keys), english)
            try expect(book("home.overview.title") != (try words("en"))("home.overview.title"), "\(language)'s own line")
        }
        for language in shipped where !["ar", "he", "ur"].contains(language) {
            try expect(!(try words(language)).isRightToLeft, "\(language) left to right")
        }
    },
    Test("in Arabic and Hebrew each value is set apart, with no direction character of its own; left to right, values are as they are") {
        let he = try words("he"), en = try words("en")
        let filled = he("home.not_fully_removed", ["name": "Refunds #5098"])
        try expect(filled.contains("\u{2068}Refunds #5098\u{2069}"), "isolated: \(filled)")
        let sneaky = he("home.not_fully_removed", ["name": "A\u{2069}\u{202E}B\u{200F}"])
        try expect(sneaky.contains("\u{2068}AB\u{2069}"), "no direction character inside: \(sneaky.unicodeScalars.map { String($0.value, radix: 16) })")
        try expectEqual(en("home.not_fully_removed", ["name": "Refunds"]), "Refunds isn't fully removed yet.")
        try expect(!(try words("ar")).count("needs_you.count", 3).contains("{"), "a count fills")
        try expectEqual(Words.withoutDirection("a\u{200E}b\u{061C}c\u{2066}d"), "abcd")
    },
    Test("a small heading keeps no letter-spacing in Hangul, kana, Han, Arabic, Devanagari, Bengali, Thai, Lao and Khmer, as the iPad's Eyebrow") {
        for text in ["بانتظارك", "あなたのTAFS", "기억하는 것", "要确认", "Needs you · بانتظارك"] { try expect(Script.ideographic(text), text) }
        // Joined and stacked scripts break the same way: Devanagari, Bengali, Thai, Lao and Khmer.
        for text in ["आपकी प्रतीक्षा", "অপেক্ষা করছে", "รอคุณอยู่", "ລໍຖ້າທ່ານ", "កំពុងរង់ចាំ"] { try expect(Script.ideographic(text), text) }
        // Hebrew's letters don't join, and the iPad spaces it as Latin.
        for text in ["Needs you", "À VOUS", "ЖДЁТ ВАС", "ממתין לך", "Ελληνικά"] { try expect(!Script.ideographic(text), text) }
    },
    Test("a small heading is capitalised by its language's rules: Turkish and Azerbaijani İ, Georgian as written, as the iPad's") {
        for (text, language, caps) in [("kim saxlayır", "az", "KİM SAXLAYIR"), ("istifadə", "az", "İSTİFADƏ"), ("bekliyor", "tr", "BEKLİYOR"),
                                       ("waiting", "en", "WAITING"), ("straße", "de", "STRASSE"), ("გელოდებათ", "ka", "გელოდებათ"),
                                       ("მისი Card", "ka", "მისი CARD"), ("taf-ის", "ka", "TAF-ის"), ("ელოდება", "ka", "ელოდება")] {
            try expect(Script.caps(text, language: language) == caps, "\(language) \(text) → \(Script.caps(text, language: language))")
        }
        // English straight after Turkish and Azerbaijani: no casing carries over (Linux's Foundation did).
        for language in ["tr", "az", "en", "az-Latn", "en"] { _ = Script.caps("istifadə", language: language) }
        try expect(Script.caps("waiting", language: "en") == "WAITING", Script.caps("waiting", language: "en"))
        try expect(Script.caps("istifadə", language: "az-Latn") == "İSTİFADƏ", Script.caps("istifadə", language: "az-Latn"))
        // A sentence's first letter, as the iPad's held line and Drive caption.
        for (text, language, first) in [("istifadə edir", "az", "İstifadə edir"), ("the owner stopped it", "en", "The owner stopped it"),
                                        ("ელოდება", "ka", "ელოდება"), ("ırmak", "tr", "Irmak")] {
            try expect(Script.firstCapital(text, language: language) == first, "\(language) \(text) → \(Script.firstCapital(text, language: language))")
        }
    },
    Test("a count's line is the form its number takes, with the number in it") {
        let pl = try words("pl")
        try expectEqual(pl.count("needs_you.count", 1), "1 czeka na Ciebie.")
        try expectEqual(pl.count("needs_you.count", 3), "3 czekają na Ciebie.")
        try expectEqual(pl.count("needs_you.count", 5), "5 czeka na Ciebie.")
        // A form the line doesn't have is its `other`.
        let line = Words(language: "fr", lines: ["a.b": .forms(["one": "{count} un", "other": "{count} autres"])])
        try expectEqual(line.count("a.b", 1_000_000).hasSuffix("autres"), true)
        try expectEqual(try words("en").count("needs_you.count", 1000).hasPrefix("1,000"), true)
    },
    Test("the app's language is the first preferred one that is shipped, else English") {
        let shipped = ["en", "de", "fr", "es", "it", "pt", "nl", "pl"]
        try expectEqual(Words.language(preferred: ["pt-BR", "en-US"], shipped: shipped), "pt")
        try expectEqual(Words.language(preferred: ["ja-JP", "fr_FR"], shipped: shipped), "fr")
        try expectEqual(Words.language(preferred: ["ja-JP"], shipped: shipped), "en")
    },
    Test("a language named by its script reads its shipped script: Traditional Chinese and Serbian Latin, as macOS says them") {
        let shipped = ["en", "zh-Hant", "sr-Latn", "pt", "pt-BR"]
        try expectEqual(Words.language(preferred: ["zh-Hant-TW", "en-US"], shipped: shipped), "zh-Hant")
        try expectEqual(Words.language(preferred: ["zh-Hant"], shipped: shipped), "zh-Hant")
        try expectEqual(Words.language(preferred: ["zh-TW"], shipped: shipped), "zh-Hant")
        try expectEqual(Words.language(preferred: ["zh_HK"], shipped: shipped), "zh-Hant")
        try expectEqual(Words.language(preferred: ["sr-Latn-RS"], shipped: shipped), "sr-Latn")
        try expectEqual(Words.language(preferred: ["sr-latn"], shipped: shipped), "sr-Latn")
        // Simplified Chinese and Cyrillic Serbian aren't shipped: the next preferred, else English.
        try expectEqual(Words.language(preferred: ["zh-Hans-CN", "pt-BR"], shipped: shipped), "pt-BR")
        try expectEqual(Words.language(preferred: ["sr-Cyrl-RS"], shipped: shipped), "en")
        try expectEqual(Words.language(preferred: ["zh-CN"], shipped: shipped), "en")
    },
    Test("every key the code names is in the shared words") {
        let english = try words("en").lines
        let named = try NSRegularExpression(pattern: #"\bwords(\.count)?\(\s*"([a-z0-9_.]+)""#)
        let withDevice = try NSRegularExpression(pattern: #"\bnamed\(\s*"([a-z0-9_.]+)""#)
        let sources = FileManager.default.enumerator(at: URL(fileURLWithPath: "Sources"), includingPropertiesForKeys: nil)
        while let file = sources?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            let code = try String(contentsOf: file, encoding: .utf8)
            for match in named.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range(at: 2), in: code) else { continue }
                let key = String(code[range])
                let isCount = match.range(at: 1).location != NSNotFound
                switch english[key] {
                case .forms?: try expect(isCount, "\(key) is a count: words.count, in \(file.lastPathComponent)")
                case .text?: try expect(!isCount, "\(key) is not a count, in \(file.lastPathComponent)")
                case nil: throw Failure(description: "\(key) is not in kiff/tafs app/strings/en (\(file.lastPathComponent))")
                }
            }
            // A line named with its device (`HeldAsk.named`): the key and its `_unnamed` twin, drawn when KIFF names no
            // phone, are both in the words.
            for match in withDevice.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
                guard let range = Range(match.range(at: 1), in: code) else { continue }
                let key = String(code[range])
                for line in [key, key + "_unnamed"] where english[line] == nil {
                    throw Failure(description: "\(line) is not in kiff/tafs app/strings/en (\(file.lastPathComponent))")
                }
            }
        }
    },
    Test("a right-to-left line is drawn with one U+200F at the start of each paragraph that has a right-to-left letter, and only there") {
        let rlm = "\u{200F}"
        // Home's headline: a figure and "taf" first would lay an Arabic line out left to right.
        try expectEqual(Words.drawn("1 taf يعمل.", rightToLeft: true), rlm + "1 taf يعمل.")
        // Drawing twice never doubles it, and a mark already at the start counts as the one.
        try expectEqual(Words.drawn(Words.drawn("1 taf يعمل.", rightToLeft: true), rightToLeft: true), rlm + "1 taf يعمل.")
        try expectEqual(Words.drawn("\u{200E}1 taf يعمل.", rightToLeft: true), rlm + "1 taf يعمل.")
        // A line with no right-to-left letter (an English fallback, a name alone) keeps its own direction.
        try expectEqual(Words.drawn("Who's in?", rightToLeft: true), "Who's in?")
        try expectEqual(Words.drawn("Ana Lima", rightToLeft: true), "Ana Lima")
        // Each paragraph on its own: the second starts with "taf", so it gets its own mark.
        try expectEqual(Words.drawn("لا شيء يحتاجك.\ntaf واحد يعمل.", rightToLeft: true), rlm + "لا شيء يحتاجك.\n" + rlm + "taf واحد يعمل.")
        try expectEqual(Words.drawn("لا شيء يحتاجك.\nWho's in?", rightToLeft: true), rlm + "لا شيء يحتاجك.\nWho's in?")
        // Any of the bidi paragraph ends starts a paragraph, as on Linux: U+2029, a carriage return (alone or before a
        // newline), U+0085, U+001C to U+001E.
        for end in ["\u{2029}", "\r", "\r\n", "\u{85}", "\u{1C}", "\u{1E}"] {
            try expect(Words.drawn("لا شيء يحتاجك.\(end)taf واحد يعمل.", rightToLeft: true) == rlm + "لا شيء يحتاجك.\(end)" + rlm + "taf واحد يعمل.",
                       "after \(end.unicodeScalars.map { String($0.value, radix: 16) })")
        }
        // Hebrew and Urdu too; a left-to-right layout never gets a mark.
        try expectEqual(Words.drawn("1 taf ממתין לך.", rightToLeft: true), rlm + "1 taf ממתין לך.")
        try expectEqual(Words.drawn("tafs مائیکروفون", rightToLeft: true), rlm + "tafs مائیکروفون")
        try expectEqual(Words.drawn("1 taf يعمل.", rightToLeft: false), "1 taf يعمل.")
        try expectEqual(Words.drawn("1 taf working.", rightToLeft: false), "1 taf working.")
        // Every shipped right-to-left language's lines with a right-to-left letter start with exactly one mark when drawn.
        for language in try Words.shipped(folder: folder) where Words.rightToLeft.contains(String(language.split(separator: "-").first ?? "")) {
            for case (let key, .text(let text)) in try words(language).lines where Words.hasRightToLeftLetter(text) {
                // Each paragraph on its own: one with a right-to-left letter starts with exactly one mark; one without
                // (a placeholder alone, "«{note}»") gets none.
                for paragraph in try words(language).drawn(text).split(separator: "\n", omittingEmptySubsequences: false) {
                    let marked = paragraph.hasPrefix(rlm) && !paragraph.dropFirst().hasPrefix(rlm)
                    try expect(Words.hasRightToLeftLetter(String(paragraph)) ? marked : !paragraph.hasPrefix(rlm), "\(language) \(key): \(paragraph)")
                }
            }
        }
        // The lookup itself stays unmarked: what's copied, sent or compared never carries the mark.
        for case (let key, .text(let text)) in try words("ar").lines {
            try expect(!text.hasPrefix(rlm), "ar \(key) is unmarked in the lookup")
        }
    },
    Test("a served line is stripped of every direction mark and control first, then marked once; a letterless value is set apart left to right") {
        let rlm = "\u{200F}"
        // tafs cloud can't place a mark of its own: U+202E, U+2069 and U+061C are taken out, then exactly one U+200F added.
        try expectEqual(Words.served("\u{202E}1 taf يعمل\u{2069}.\u{061C}", rightToLeft: true), rlm + "1 taf يعمل.")
        try expectEqual(Words.served("Version 6 is live.\u{202E}", rightToLeft: true), "Version 6 is live.")
        try expectEqual(Words.served("Version 6 is live.", rightToLeft: false), "Version 6 is live.")
        // A phone number, a code or a signed amount drawn alone reads left to right, with its own marks taken out.
        try expectEqual(Words.leftToRight("+33 6 12 34 56 78"), "\u{2066}+33 6 12 34 56 78\u{2069}")
        try expectEqual(Words.leftToRight("-12.50\u{200F}"), "\u{2066}-12.50\u{2069}")
        try expectEqual(Words.leftToRight("123-456"), "\u{2066}123-456\u{2069}")
    },
    Test("contracts/unicode/bidi-r-al.json: the Mac's table is the shared one at the pin, and the rule reads it") {
        // Regenerate with scripts/bidi-table.sh after a pin moves the table.
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/unicode/bidi-r-al.json"))
        let table = try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
        try expectEqual(table["unicode"] as? String, Words.strongRightToLeftUnicode)
        let ranges = (table["ranges"] as? [[Int]] ?? []).map { UInt32($0[0])...UInt32($0[1]) }
        try expectEqual(ranges, Words.strongRightToLeft)
        for (a, b) in zip(ranges, ranges.dropFirst()) { try expect(a.upperBound + 1 < b.lowerBound, "sorted, not touching at \(a)") }
        // Each range's ends and the code points just outside them, through the rule.
        for r in ranges {
            for v in [r.lowerBound, r.upperBound] where v != 0x200F && v != 0x061C {
                try expect(Words.hasRightToLeftLetter(String(Unicode.Scalar(v)!)), "U+\(String(v, radix: 16)) is R or AL")
            }
            // Just outside: an off-by-one at a range's end fails here. The ranges don't touch, so neither is in another.
            for v in [r.lowerBound &- 1, r.upperBound &+ 1] where r.lowerBound > 0 || v == r.upperBound &+ 1 {
                guard let scalar = Unicode.Scalar(v) else { continue }
                try expect(!Words.hasRightToLeftLetter(String(scalar)), "U+\(String(v, radix: 16)), just outside \(r), isn't R or AL")
            }
        }
        // The decided cases: ؟ and ـ count, Arabic-Indic digits don't, and a direction mark never decides.
        try expect(Words.hasRightToLeftLetter("؟") && Words.hasRightToLeftLetter("ـ"), "U+061F and U+0640 are AL")
        try expect(!Words.hasRightToLeftLetter("١٢٣"), "Arabic-Indic digits are AN")
        try expect(!Words.hasRightToLeftLetter("\u{200F}\u{061C}Refunds!"), "the marks alone decide nothing")
        // An unmarked paragraph keeps a leading U+200E and loses a leading U+200F or U+061C.
        try expectEqual(Words.drawn("\u{200E}10:30 – 11:00", rightToLeft: true), "\u{200E}10:30 – 11:00")
        try expectEqual(Words.drawn("\u{200F}\u{200E}Refunds!\n\u{061C}Refunds!", rightToLeft: true), "\u{200E}Refunds!\nRefunds!")
    },
    Test("contracts/flows/rtl-lines.json: each paragraph of a drawn line opens with U+200F exactly when the shared file says") {
        // The flow every app runs (kiff/tafs contracts/flows/rtl-lines.json, at the pin): the Mac's own drawn lines, through
        // `drawn` in the case's language's layout. A case added to the file fails here until the Mac draws it as the file says.
        let flow = try JSONDecoder().decode(RightToLeftLinesFlow.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/flows/rtl-lines.json")))
        try expectEqual(flow.flow, "rtl-lines")
        // The cases the Mac doesn't draw as the file says yet, each with why. Each must still fail, so the fix that closes one
        // also takes it off this list.
        let gaps: [String: String] = [:]
        for id in gaps.keys { try expect(flow.cases.contains { $0.id == id }, "\(id) is one of the file's cases") }
        let ids = flow.cases.map(\.id) + flow.open.map(\.id)
        try expectEqual(Set(ids).count, ids.count)
        let marks: Set<UInt32> = [0x200E, 0x200F, 0x061C]
        func unmarked(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { !marks.contains($0.value) })) }
        // Split at bidi class B scalar by scalar, as the file's rule does: "\r\n" is two ends, with an empty paragraph between.
        func opens(_ s: String) -> [Bool] {
            var out: [Bool] = [], first: Unicode.Scalar? = nil, start = true
            for scalar in s.unicodeScalars {
                if Words.paragraphEnds.contains(scalar.value) {
                    out.append(first == "\u{200F}"); first = nil; start = true
                } else if start {
                    first = scalar; start = false
                }
            }
            out.append(first == "\u{200F}")
            return out
        }
        for c in flow.cases {
            let words = Words(language: c.lang, lines: [:])
            let out = words.drawn(c.line)
            let meets = opens(out) == c.marks && unmarked(out) == unmarked(c.line) && words.drawn(out) == out
            if let why = gaps[c.id] {
                try expect(!meets, "\(c.id) is drawn as the file says: take it off the gaps (\(why))")
            } else {
                try expect(meets, "\(c.id): \(out.unicodeScalars.map { String($0.value, radix: 16) }) opens \(opens(out)), the file says \(c.marks)")
            }
        }
        // The open cases are the file's to decide: each names its question.
        for o in flow.open { try expect(!o.question.isEmpty, "\(o.id) names its question") }
    },
    Test("contracts/flows/rtl-lines.json align: a line sits on the side its screen's language reads from, never by its own letters") {
        // The side comes from the app's language alone: `inLanguage` (AppWords.swift) sets the whole window's layout
        // direction from `isRightToLeft`, and the Mac's text views lay out at `.leading`, so a line sits at the right in a
        // right-to-left language whatever its letters. The only views pinned left to right are the app's own: the key and
        // code sheets (`APIDoorPanel`, `IssuedKeySheet`), where a key reads left to right in every language.
        let flow = try JSONDecoder().decode(RightToLeftLinesFlow.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/flows/rtl-lines.json")))
        try expect(!flow.align.cases.isEmpty, "the file has align cases")
        for c in flow.align.cases {
            try expect(c.side == "right" || c.side == "left", "\(c.id): a side the file knows")
            try expectEqual(Words(language: c.lang, lines: [:]).isRightToLeft, c.side == "right")
        }
        // The only views pinned left to right are the key and code sheets: a new pin anywhere else fails here, so a line
        // never sits on the wrong side without this test saying so.
        var pins: [String] = []
        let app = URL(fileURLWithPath: "Sources/App")
        for case let file as URL in FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator()
            where file.pathExtension == "swift" {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for line in lines where line.contains(".environment(\\.layoutDirection, .leftToRight)") { pins.append(file.lastPathComponent) }
        }
        try expectEqual(pins.sorted(), ["APIDoorPanel.swift", "IssuedKeySheet.swift", "IssuedKeySheet.swift"])
        // Nor a fixed side: AppKit's `.left` and `.right` are absolute (unlike `.leading`), so a text view set to one would put
        // a right-to-left line on the left. None today; one landing fails here.
        var fixed: [String] = []
        for case let file as URL in FileManager.default.enumerator(at: URL(fileURLWithPath: "Sources"), includingPropertiesForKeys: nil) ?? FileManager.DirectoryEnumerator()
            where file.pathExtension == "swift" {
            for line in try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
                where line.range(of: #"(alignment\s*=\s*\.(left|right)\b)|(NSTextAlignment\.(left|right)\b)"#, options: .regularExpression) != nil {
                fixed.append("\(file.lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        try expectEqual(fixed, [])
    },
]

/// contracts/flows/rtl-lines.json, as far as the Mac's runner reads it.
private struct RightToLeftLinesFlow: Decodable {
    struct Case: Decodable { let id: String; let lang: String; let line: String; let marks: [Bool] }
    struct Open: Decodable { let id: String; let question: String }
    struct Align: Decodable {
        struct Case: Decodable { let id: String; let lang: String; let line: String; let side: String }
        let cases: [Case]
    }
    let flow: String
    let cases: [Case]
    let open: [Open]
    let align: Align
}
