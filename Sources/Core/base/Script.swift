import Foundation

/// What a line's script asks of the app's small capitals headings (`Eyebrow`).
enum Script {
    /// Whether a line is written in Hangul, kana, Han or Arabic script, or in Devanagari, Bengali, Thai, Lao or Khmer,
    /// which a monospaced face and letter-spacing only pull apart (Arabic's letters join, Devanagari's and Bengali's
    /// headstrokes and Thai's, Lao's and Khmer's stacked marks break the same way). The iPad's `Eyebrow.ideographic`
    /// (kiff/tafs `ios/Tafs/Design/Components.swift`) and Linux's `words::ideographic`, range for range.
    static func ideographic(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x1100...0x11FF).contains(s.value) || (0x3040...0x30FF).contains(s.value) || (0x3130...0x318F).contains(s.value)
                || (0x3400...0x4DBF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value) || (0xAC00...0xD7AF).contains(s.value)
                || (0x0600...0x06FF).contains(s.value) || (0x0750...0x077F).contains(s.value) || (0x08A0...0x08FF).contains(s.value)
                || (0xFB50...0xFDFF).contains(s.value) || (0xFE70...0xFEFF).contains(s.value)
                || (0x0900...0x097F).contains(s.value) || (0x0980...0x09FF).contains(s.value) || (0x0E00...0x0E7F).contains(s.value)
                || (0x0E80...0x0EFF).contains(s.value) || (0x1780...0x17FF).contains(s.value)
        }
    }

    /// A line in capitals by its language's own rules, not Swift's locale-free ones: Turkish and Azerbaijani capitalise
    /// "i" as "İ" ("KİM", "İSTİFADƏ"), never "I". Georgian letters stay as written (Mkhedruli, never Mtavruli, which
    /// Georgian text isn't written in); a Latin name among them (KIFF, Card) still goes to capitals. The iPad's
    /// `Eyebrow.caps` (kiff/tafs `ios/Tafs/Design/Components.swift`), rule for rule.
    ///
    /// It never leans on a locale's casing: Linux's Foundation carries Turkish casing into a later call ("WAİTİNG" in
    /// English after Turkish). Turkish and Azerbaijani map "i" to "İ" first, then every language goes to Unicode's own
    /// capitals, where "ı" is "I". The same on every Foundation, as Linux's `upper_in`.
    static func caps(_ text: String, language: String) -> String {
        let dotted = ["tr", "az"].contains(String(language.lowercased().prefix { $0 != "-" && $0 != "_" }))
        var out = ""
        var run = ""
        func flush() {
            out += (dotted ? run.replacingOccurrences(of: "i", with: "İ") : run).uppercased()
            run = ""
        }
        for character in text {
            if georgian(character) {
                flush()
                out.append(character)
            } else {
                run.append(character)
            }
        }
        flush()
        return out
    }

    /// A sentence's first letter in capitals by the same rule ("İstifadə", a Georgian letter as written), the rest as it is:
    /// the iPad's `AppModel.amountLine` and `DriveSession.sentence`.
    static func firstCapital(_ text: String, language: String) -> String {
        caps(String(text.prefix(1)), language: language) + text.dropFirst()
    }

    /// Georgian script: Mkhedruli and Asomtavruli (U+10A0–10FF), Mtavruli (U+1C90–1CBF), Nuskhuri (U+2D00–2D2F).
    static func georgian(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        return (0x10A0...0x10FF).contains(scalar) || (0x1C90...0x1CBF).contains(scalar) || (0x2D00...0x2D2F).contains(scalar)
    }
}
