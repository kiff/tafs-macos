import Foundation

/// The Markdown that Coach's and a taf's words are drawn with, read as the iPad's `MarkdownText`
/// reads it, so no mark shows as written: **bold**, *italic*, `code`, headings, and bulleted
/// and numbered items. A link ("[label](address)", or a bare `https://…`) keeps its address with
/// its words, for the view to draw as a link that asks before anything opens (`ChatLink`); an
/// image is its words only. HTML, and a mark with no partner, stay as written, so nothing the
/// model writes can look like one of the app's own controls.
enum Rich {
    struct Span: Equatable {
        let text: String
        var bold = false
        var italic = false
        /// Inline code: drawn in the monospaced face, with no marks read inside it.
        var code = false
        /// The address these words link to, as written: never opened without `ChatLink.ask`.
        var link: String? = nil
    }

    /// Whether a line draws a link (a clean address `ChatLink.ask` would open). Such a line isn't selectable on the Mac:
    /// on macOS 12 a click on a link in selectable text skips the app's `openURL`, so the link would open nothing.
    static func opensAnAddress(_ spans: [Span]) -> Bool {
        spans.contains { span in
            guard let address = span.link, case .open = ChatLink.ask(address) else { return false }
            return true
        }
    }

    enum Block: Equatable {
        case paragraph([Span])
        case bullet([Span])
        /// A numbered item, with its number as written ("1.").
        case numbered(String, [Span])
        /// A heading ("## What I'll do"), drawn a step larger and semibold.
        case heading([Span])
        /// A fenced code block's lines, as written: no mark is read inside it.
        case code(String)
    }

    /// The longest text read for marks; a longer one is drawn plain.
    static let longest = 20_000

    /// An answer still being written, with what it's in the middle of closed, so no Markdown
    /// symbol shows while it streams, as the iPad's `MarkdownBlock.healed` (kiff/tafs#285): bold
    /// or inline code left open, a link whose address isn't in yet (its text shows), a mark just
    /// opened with nothing after it. An open code block needs nothing: `blocks` draws it as code
    /// until it closes.
    static func healed(_ text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        let fences = lines.filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }.count
        guard fences % 2 == 0, var last = lines.popLast() else { return text }
        last = last.replacingOccurrences(of: #"\[([^\]]*)\]\([^)]*$"#, with: "$1", options: .regularExpression)
        last = last.replacingOccurrences(of: #"\[([^\]]*)$"#, with: "$1", options: .regularExpression)
        // A mark just opened, with nothing after it yet ("Refunded **"), goes until its words
        // come. One right after a word closes what it opened, and stays.
        while let end = last.last, end == "*" || end == "_" || end == "`" {
            let before = last.dropLast(last.reversed().prefix { $0 == end }.count)
            guard before.last.map({ $0.isWhitespace }) ?? true else { break }
            last = String(before)
        }
        if last.components(separatedBy: "**").count % 2 == 0 { last += "**" }
        if last.filter({ $0 == "`" }).count % 2 == 1 { last += "`" }
        return (lines + [last]).joined(separator: "\n")
    }

    /// How much of an answer streaming in shows after one more frame (16 ms), as the iPad's
    /// `SteadyMarkdown` paces it: at least two characters, else a sixth of what's left, so it
    /// reads at an even pace rather than in the bursts it arrives in, and catches up in a few
    /// frames.
    static func paced(_ shown: Int, toward target: Int) -> Int {
        guard shown < target else { return target }
        return min(target, shown + max(2, (target - shown + 5) / 6))
    }

    static func blocks(_ text: String) -> [Block] {
        guard text.count <= longest else { return [.paragraph([Span(text: text)])] }
        var out: [Block] = []
        // Lines inside a ``` fence, while one is open. One never closed stays code to the end,
        // as the iPad's `MarkdownText` draws it while an answer streams.
        var code: [String]?
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if let lines = code {
                    out.append(.code(lines.joined(separator: "\n")))
                    code = nil
                } else {
                    code = []
                }
                continue
            }
            if code != nil { code?.append(line); continue }
            if trimmed.isEmpty { continue }
            if let words = heading(trimmed) {
                out.append(.heading(spans(words)))
            } else if case let (number, words)? = numbered(trimmed) {
                out.append(.numbered(number, spans(words)))
            } else if let item = bullet(trimmed) {
                out.append(.bullet(spans(item)))
            } else {
                out.append(.paragraph(spans(trimmed)))
            }
        }
        if let lines = code { out.append(.code(lines.joined(separator: "\n"))) }
        return out
    }

    /// A heading's words: one to six "#", then a space.
    private static func heading(_ line: String) -> String? {
        let marks = line.prefix { $0 == "#" }.count
        guard (1...6).contains(marks), line.dropFirst(marks).first == " " else { return nil }
        let rest = line.dropFirst(marks).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    /// A numbered item: one to three digits, "." or ")", then a space.
    private static func numbered(_ line: String) -> (String, String)? {
        let digits = line.prefix { $0.isASCII && $0.isNumber }
        guard (1...3).contains(digits.count) else { return nil }
        let after = line.dropFirst(digits.count)
        guard let mark = after.first, mark == "." || mark == ")", after.dropFirst().first == " " else { return nil }
        let rest = after.dropFirst(2).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : (String(digits) + ".", rest)
    }

    /// The words of a list item, when the line starts one: "- ", "* " or "• ".
    private static func bullet(_ line: String) -> String? {
        for mark in ["- ", "* ", "• "] where line.hasPrefix(mark) {
            let rest = String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty ? nil : rest
        }
        return nil
    }

    /// A line's words, with its inline marks read. A mark with no partner stays as written.
    static func spans(_ line: String) -> [Span] {
        var out: [Span] = []
        inline(Array(line), bold: false, italic: false, link: nil, into: &out)
        // Neighbours drawn the same way are one span.
        var joined: [Span] = []
        for span in out {
            if let last = joined.last, last.bold == span.bold, last.italic == span.italic, last.code == span.code, last.link == span.link {
                joined[joined.count - 1] = Span(text: last.text + span.text, bold: span.bold, italic: span.italic, code: span.code, link: span.link)
            } else {
                joined.append(span)
            }
        }
        return joined.isEmpty ? [Span(text: line)] : joined
    }

    private static func inline(_ c: [Character], bold: Bool, italic: Bool, link: String?, into out: inout [Span]) {
        var plain = ""
        func flush() {
            if !plain.isEmpty { out.append(Span(text: plain, bold: bold, italic: italic, link: link)) }
            plain = ""
        }
        var i = 0
        while i < c.count {
            let ch = c[i]
            if ch == "`", let end = find(c, "`", from: i + 1), end > i + 1 {
                flush()
                out.append(Span(text: String(c[(i + 1)..<end]), bold: bold, italic: italic, code: true, link: link))
                i = end + 1
                continue
            }
            if ch == "*", i + 1 < c.count, c[i + 1] == "*", let end = find(c, "**", from: i + 2), end > i + 2 {
                flush()
                inline(Array(c[(i + 2)..<end]), bold: true, italic: italic, link: link, into: &out)
                i = end + 2
                continue
            }
            if ch == "*" || ch == "_", !italic, opens(c, at: i), let end = closes(c, ch, from: i + 1) {
                flush()
                inline(Array(c[(i + 1)..<end]), bold: bold, italic: true, link: link, into: &out)
                i = end + 1
                continue
            }
            let image = ch == "!" && i + 1 < c.count && c[i + 1] == "["
            let at = image ? i + 1 : i
            if c[at] == "[", case let (label, address, next)? = Self.link(c, at: at) {
                flush()
                // An image is its words only; a link inside a link keeps the outer address.
                let to = image || link != nil ? link : address
                if label.isEmpty || label.allSatisfy(\.isWhitespace) {
                    if let to { out.append(Span(text: ChatLink.shown(to), bold: bold, italic: italic, link: to)) }
                } else {
                    inline(label, bold: bold, italic: italic, link: to, into: &out)
                    // A label that names another host than the address's says where it really goes.
                    if let to, to == address, let note = ChatLink.realHostNote(label: String(label), address: to) {
                        out.append(Span(text: note, bold: bold, italic: italic, link: to))
                    }
                }
                i = next
                continue
            }
            // A bare https address, at a word's start: drawn decoded, its host first, and kept as written.
            if link == nil, ch == "h", i == 0 || c[i - 1].isWhitespace || c[i - 1] == "(", let end = bare(c, at: i) {
                flush()
                let address = String(c[i..<end])
                out.append(Span(text: ChatLink.shown(address), bold: bold, italic: italic, link: address))
                i = end
                continue
            }
            plain.append(ch)
            i += 1
        }
        flush()
    }

    /// Where a run of characters starts, at or after `from`.
    private static func find(_ c: [Character], _ pattern: String, from: Int) -> Int? {
        let p = Array(pattern)
        guard from <= c.count - p.count else { return nil }
        for j in from...(c.count - p.count) where Array(c[j..<(j + p.count)]) == p { return j }
        return nil
    }

    /// An emphasis mark opens when a word follows it, and "_" only outside a word (snake_case).
    private static func opens(_ c: [Character], at i: Int) -> Bool {
        guard i + 1 < c.count, !c[i + 1].isWhitespace, c[i + 1] != c[i] else { return false }
        if c[i] == "_", i > 0, c[i - 1].isLetter || c[i - 1].isNumber { return false }
        return true
    }

    /// Its partner: the same mark after a word, and for "_" not inside a word.
    private static func closes(_ c: [Character], _ mark: Character, from: Int) -> Int? {
        var j = from + 1
        while j < c.count {
            if c[j] == mark, !c[j - 1].isWhitespace, j + 1 >= c.count || c[j + 1] != mark {
                if mark == "_", j + 1 < c.count, c[j + 1].isLetter || c[j + 1].isNumber { j += 1; continue }
                return j
            }
            j += 1
        }
        return nil
    }

    /// A link "[label](address)": its label, its address as written, and where the text goes on after it.
    private static func link(_ c: [Character], at i: Int) -> ([Character], String, Int)? {
        guard let close = find(c, "]", from: i + 1), close > i, close + 1 < c.count, c[close + 1] == "(",
              let end = find(c, ")", from: close + 2) else { return nil }
        let address = String(c[(close + 2)..<end]).trimmingCharacters(in: .whitespaces)
        guard close > i + 1 || !address.isEmpty else { return nil }
        return (Array(c[(i + 1)..<close]), address, end + 1)
    }

    /// Where a bare "https://…" at i ends: at a space, or before closing punctuation that ends a sentence.
    private static func bare(_ c: [Character], at i: Int) -> Int? {
        let scheme = Array("https://")
        guard i + scheme.count < c.count, String(c[i..<(i + scheme.count)]).lowercased() == "https://" else { return nil }
        var end = i + scheme.count
        while end < c.count, !c[end].isWhitespace, c[end] != "<", c[end] != ">", c[end] != "\"" { end += 1 }
        while end > i + scheme.count, ".,;:!?)'".contains(c[end - 1]) { end -= 1 }
        return end > i + scheme.count ? end : nil
    }
}
