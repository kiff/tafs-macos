import Foundation

/// What a line's script asks of the app's small capitals headings (`Eyebrow`).
enum Script {
    /// Whether a line is written in Hangul, kana, Han or Arabic script, which a monospaced face and letter-spacing
    /// only pull apart (Arabic's letters join, so spacing them breaks the word). The iPad's `Eyebrow.ideographic`
    /// (kiff/tafs `ios/Tafs/Design/Components.swift`), range for range.
    static func ideographic(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x1100...0x11FF).contains(s.value) || (0x3040...0x30FF).contains(s.value) || (0x3130...0x318F).contains(s.value)
                || (0x3400...0x4DBF).contains(s.value) || (0x4E00...0x9FFF).contains(s.value) || (0xAC00...0xD7AF).contains(s.value)
                || (0x0600...0x06FF).contains(s.value) || (0x0750...0x077F).contains(s.value) || (0x08A0...0x08FF).contains(s.value)
                || (0xFB50...0xFDFF).contains(s.value) || (0xFE70...0xFEFF).contains(s.value)
        }
    }

    /// A line in capitals by its language's own rules, not Swift's locale-free ones: Turkish and Azerbaijani capitalise
    /// "i" as "İ" ("KİM", "İSTİFADƏ"), never "I". Georgian letters stay as written (Mkhedruli, never Mtavruli, which
    /// Georgian text isn't written in); a Latin name among them (KIFF, Card) still goes to capitals. The iPad's
    /// `Eyebrow.caps` (kiff/tafs `ios/Tafs/Design/Components.swift`), rule for rule.
    static func caps(_ text: String, language: String) -> String {
        let locale = Locale(identifier: language)
        var out = ""
        var run = ""
        for character in text {
            if georgian(character) {
                out += run.uppercased(with: locale)
                run = ""
                out.append(character)
            } else {
                run.append(character)
            }
        }
        return out + run.uppercased(with: locale)
    }

    /// Georgian script: Mkhedruli and Asomtavruli (U+10A0–10FF), Mtavruli (U+1C90–1CBF), Nuskhuri (U+2D00–2D2F).
    static func georgian(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first?.value else { return false }
        return (0x10A0...0x10FF).contains(scalar) || (0x1C90...0x1CBF).contains(scalar) || (0x2D00...0x2D2F).contains(scalar)
    }
}
