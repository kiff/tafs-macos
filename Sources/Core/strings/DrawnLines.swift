import Foundation

/// A line as it's drawn in a right-to-left layout. SwiftUI's `Text` on macOS 12 lays a paragraph out by its first strong
/// letter, not by the window's direction, so an Arabic line that starts with a figure or a Latin word ("1 taf يعمل.")
/// would read left to right. Each paragraph that has a right-to-left letter therefore starts with one U+200F RIGHT-TO-LEFT
/// MARK, added at draw time only: the words lookup stays unmarked, so nothing copied, sent, signed or put in the Record
/// carries it (docs/languages.md). The same rule as Linux's `in_layout`, Windows' `TakesLayoutDirection`, tafs cloud's
/// Apple alerts (`inDirectionFor`) and Android's base direction.
extension Words {
    /// Whether the text has a letter of a script written right to left: the same scripts as tafs cloud's alerts
    /// (`RIGHT_TO_LEFT_LETTER`, kiff/tafs `runtime/src/cloud/push.ts`): Arabic, Hebrew, Syriac, Thaana, N'Ko, Samaritan,
    /// Mandaic, Adlam and Hanifi Rohingya, by their Unicode blocks. A block holds that script's digits and punctuation too, so
    /// a paragraph of Arabic-Indic digits alone counts here, as it does for the alerts; Linux and Android test the bidi class
    /// (R/AL) instead, and differ only there, which no shipped line hits.
    static func hasRightToLeftLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            switch s.value {
            case 0x0591...0x05F4, 0xFB1D...0xFB4F: return true // Hebrew
            case 0x0600...0x06FF, 0x0750...0x077F, 0x0870...0x08FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: return s.value != 0x061C // Arabic (not its mark)
            case 0x10E60...0x10E7F, 0x10EC0...0x10EFF, 0x1EE00...0x1EEFF: return true // Arabic, further planes
            case 0x0700...0x074F, 0x0860...0x086F: return true // Syriac
            case 0x0780...0x07BF: return true // Thaana
            case 0x07C0...0x07FF: return true // N'Ko
            case 0x0800...0x083F: return true // Samaritan
            case 0x0840...0x085F: return true // Mandaic
            case 0x1E900...0x1E95F: return true // Adlam
            case 0x10D00...0x10D3F: return true // Hanifi Rohingya
            default: return false
            }
        }
    }

    /// The characters that end a paragraph, as the bidi algorithm has them (class B): a newline, a carriage return, U+001C to
    /// U+001E, U+0085 and U+2029. The same set as Linux's `ends_paragraph`.
    static let paragraphEnds: Set<UInt32> = [0x0A, 0x0D, 0x1C, 0x1D, 0x1E, 0x85, 0x2029]

    /// [line] as drawn in a layout that runs right to left or not: in a right-to-left layout, each paragraph (any of
    /// `paragraphEnds` starts one) that has a right-to-left letter starts with exactly one U+200F, and any mark already at
    /// its start is taken off first, so none is doubled. A paragraph with no such letter (an English fallback, a name alone)
    /// is left as it is, so its own direction stands. In a left-to-right layout nothing changes.
    static func drawn(_ line: String, rightToLeft: Bool) -> String {
        guard rightToLeft, hasRightToLeftLetter(line) else { return line }
        var out = String.UnicodeScalarView()
        var paragraph = String.UnicodeScalarView()
        func end() {
            let bare = String(String.UnicodeScalarView(paragraph.drop { $0 == "\u{200F}" || $0 == "\u{200E}" }))
            out.append(contentsOf: (hasRightToLeftLetter(bare) ? "\u{200F}" + bare : bare).unicodeScalars)
            paragraph = String.UnicodeScalarView()
        }
        for scalar in line.unicodeScalars {
            if paragraphEnds.contains(scalar.value) {
                end()
                out.append(scalar)
            } else {
                paragraph.append(scalar)
            }
        }
        end()
        return String(out)
    }

    /// One of tafs cloud's lines drawn as the app's (Home's headline, a step, a card's title, a refusal's words): stripped
    /// of every direction mark and control character as an approval's names are (`CallNames.visible`), then marked as
    /// [drawn] marks the app's own lines. tafs cloud can't place a mark of its own anywhere in it.
    static func served(_ line: String, rightToLeft: Bool) -> String {
        drawn(CallNames.visible(line), rightToLeft: rightToLeft)
    }

    /// A value with no letter at all (a phone number, an IBAN, a code like "123-456", a signed amount drawn alone), set
    /// apart left to right with U+2066 LEFT-TO-RIGHT ISOLATE … U+2069: in a right-to-left layout it would otherwise take
    /// the screen's direction, and "+33 6…" would draw as "33 6…+". Its own marks are taken out first.
    static func leftToRight(_ value: String) -> String { "\u{2066}\(withoutDirection(value))\u{2069}" }

    /// This language's line as drawn in its own layout: [drawn], right to left when the language is.
    func drawn(_ line: String) -> String { Self.drawn(line, rightToLeft: isRightToLeft) }

    /// One of tafs cloud's lines in this language's layout: [served].
    func served(_ line: String) -> String { Self.served(line, rightToLeft: isRightToLeft) }

    /// A line by its key, as a screen draws it: the lookup (`callAsFunction`), marked by [drawn]. What a screen puts in a
    /// `Text` comes from here; a line that leaves the screen (copied, shared, compared, sent) comes from the lookup itself.
    func line(_ key: String, _ values: [String: String] = [:]) -> String { drawn(self(key, values)) }

    /// A count's line as a screen draws it: `count`, marked by [drawn].
    func lineCount(_ key: String, _ count: Int, _ values: [String: String] = [:]) -> String { drawn(self.count(key, count, values)) }
}
