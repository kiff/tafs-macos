import Foundation

/// A line as it's drawn in a right-to-left layout. SwiftUI's `Text` on macOS 12 lays a paragraph out by its first strong
/// letter, not by the window's direction, so an Arabic line that starts with a figure or a Latin word ("1 taf يعمل.")
/// would read left to right. Each paragraph that has a right-to-left letter therefore starts with one U+200F RIGHT-TO-LEFT
/// MARK, added at draw time only: the words lookup stays unmarked, so nothing copied, sent, signed or put in the Record
/// carries it (docs/languages.md). The same rule as every app's (contracts/flows/rtl-lines.json): Linux's `in_layout`,
/// Windows' `TakesLayoutDirection`, tafs cloud's Apple alerts (`inDirectionFor`) and Android's base direction.
extension Words {
    /// Whether the text holds a character of bidi class R or AL (Unicode's strong right to left, whatever its script,
    /// letter or not: the Arabic question mark counts, Arabic-Indic digits don't), the one rule every app shares
    /// (kiff/tafs contracts/flows/rtl-lines.json). Swift has no lookup for a character's bidi class, so it reads the table
    /// generated from the Unicode Character Database (`strongRightToLeft`, contracts/unicode/bidi-r-al.json). A direction
    /// mark never decides: U+200F is class R and U+061C AL, but they're the marks themselves, so they're skipped.
    static func hasRightToLeftLetter(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            let v = s.value
            guard v != 0x200E, v != 0x200F, v != 0x061C else { return false }
            var lo = 0, hi = strongRightToLeft.count - 1
            while lo <= hi {
                let mid = (lo + hi) / 2, range = strongRightToLeft[mid]
                if v < range.lowerBound { hi = mid - 1 } else if v > range.upperBound { lo = mid + 1 } else { return true }
            }
            return false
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
        guard rightToLeft else { return line }
        // A line with no mark to add and none of its own to tidy is drawn as it is.
        guard hasRightToLeftLetter(line) || line.unicodeScalars.contains(where: { $0 == "\u{200F}" || $0 == "\u{061C}" }) else { return line }
        var out = String.UnicodeScalarView()
        var paragraph = String.UnicodeScalarView()
        func end() {
            if hasRightToLeftLetter(String(paragraph)) {
                // Marked: any mark at its start goes, then exactly one U+200F.
                let bare = String(String.UnicodeScalarView(paragraph.drop { $0 == "\u{200F}" || $0 == "\u{200E}" || $0 == "\u{061C}" }))
                out.append(contentsOf: ("\u{200F}" + bare).unicodeScalars)
            } else {
                // Not marked: a leading U+200F or U+061C, which would turn it right to left, goes; a leading U+200E stays,
                // since in a paragraph of figures alone it's what keeps their order as written.
                var lead = String.UnicodeScalarView(), rest = Substring.UnicodeScalarView(paragraph)
                while let first = rest.first, first == "\u{200F}" || first == "\u{200E}" || first == "\u{061C}" {
                    if first == "\u{200E}" { lead.append(first) }
                    rest = rest.dropFirst()
                }
                out.append(contentsOf: lead)
                out.append(contentsOf: rest)
            }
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
