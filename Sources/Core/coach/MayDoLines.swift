import Foundation

/// What a draft's owner reads, by category (KIFF's `lines`, design/card-lines.md, cloud#733), as the iPhone's
/// `AgentDraft.MayDoLines`: each line's group, category and served words. Read whole or not at all: if one line has a
/// group KIFF doesn't name, no category or no words, none is kept and the approval draws the Cards' lines, so no
/// permission is ever left unread; the draft still reads. Groups come in the approval's order
/// (design/card-lines-apple-mockup).
extension AccountClient.Draft {
    struct MayDoLines: Decodable, Equatable {
        enum Group: String, CaseIterable { case goesAhead = "goes_ahead", asksFirst = "asks_first", handsToYou = "hands_to_you", cant }
        struct Line: Equatable {
            let group: Group; let category: String; let words: String
            /// The group's heading in KIFF's words, in the chat's language (`group_words`), so the card speaks one language;
            /// nil from a KIFF that sends none, where the app's own heading stands.
            var groupWords: String? = nil
            /// What its calls do, in KIFF's words and the chat's language (`category_words`), for the small line beside it. nil
            /// where KIFF said none on purpose (a Card that leaves the calls less than the word would say) or sends none at all.
            var categoryWords: String? = nil
            /// KIFF puts it under Details on the same card (`folded: true`, the owner's shorter card, design/card-before-the-yes):
            /// said word for word there, never left out. Anything but true keeps it on top.
            var folded = false
            /// A line that buys, term by term as KIFF sends them beside it (`terms`): only where every term reads and their words
            /// joined with " · " are exactly the line's, so no term is drawn that the signed line doesn't say; else none, and the line
            /// is drawn whole.
            var terms: [Term] = []
        }
        /// One term of a line that buys: its kind, its words, and whether KIFF puts it under Details.
        struct Term: Equatable { let kind: String; let words: String; var folded = false }
        var lines: [Line] = []

        /// The one kind of term that may go under Details: how it buys (design/card-before-the-yes). A figure, a total, a way to
        /// pay, the shops, the address, whom the order names and what asks stay on top whatever their mark, as on the iPhone.
        static let foldableTerms: Set<String> = ["fills_in"]

        /// What the card draws before the yes, as the iPhone's `layout()`: on top, by group, each line KIFF didn't fold, a line
        /// that buys term by term with its folded terms left out; under Details, word for word, what was folded. Were every line
        /// folded, none is. A term row keeps its line's category and headings.
        func layout() -> (top: [(Group, [Line])], folded: [String]) {
            let fold = lines.contains { !$0.folded }
            var folded: [String] = []
            let top: [(Group, [Line])] = Group.allCases.compactMap { g in
                var rows: [Line] = []
                for l in lines where l.group == g {
                    if fold && l.folded { folded.append(l.words); continue }
                    let folds = { (t: Term) in t.folded && Self.foldableTerms.contains(t.kind) }
                    let terms = l.terms.contains { !folds($0) } ? l.terms : []
                    if terms.isEmpty {
                        rows.append(l)
                    } else {
                        for t in terms {
                            if folds(t) {
                                folded.append(t.words)
                            } else {
                                rows.append(Line(group: l.group, category: l.category, words: t.words, groupWords: l.groupWords, categoryWords: l.categoryWords))
                            }
                        }
                    }
                }
                return rows.isEmpty ? nil : (g, rows)
            }
            return (top, folded)
        }
        /// The groups drawn on top (`layout()`).
        var topGroups: [(Group, [Line])] { layout().top }
        /// What goes under Details, word for word (`layout()`).
        var foldedWords: [String] { layout().folded }

        /// A line's terms (see `Line.terms`).
        static func terms(_ raw: [RawTerm]?, joinedAs line: String) -> [Term] {
            guard let raw, !raw.isEmpty else { return [] }
            let read: [Term?] = raw.map { t in
                guard let kind = t.kind?.trimmingCharacters(in: .whitespaces), !kind.isEmpty,
                      let words = t.words, !HeldCall.showsNothing(words) else { return nil }
                return Term(kind: kind, words: words, folded: t.folded == true)
            }
            guard !read.contains(where: { $0 == nil }) else { return [] }
            let terms = read.compactMap { $0 }
            return terms.map(\.words).joined(separator: " · ") == line ? terms : []
        }
        /// A term as KIFF sends it, before it's read.
        struct RawTerm: Decodable {
            let kind: String?; let words: String?; let folded: Bool?
            enum CodingKeys: String, CodingKey { case kind, words, folded }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil
                words = (try? c.decodeIfPresent(String.self, forKey: .words)) ?? nil
                folded = (try? c.decodeIfPresent(Bool.self, forKey: .folded)) ?? nil
            }
        }
        /// KIFF sends its own words for the headings and the categories (any line carries `group_words` or `category_words`):
        /// then a line with no `category_words` has no small line at all, never the app's own word in its place, since KIFF
        /// leaves one out where it would say more than the Card does. From a KIFF that sends neither, the app's own words stand.
        var kiffWords: Bool { lines.contains { $0.groupWords != nil || $0.categoryWords != nil } }

        /// A line's small line: KIFF's words where KIFF speaks, else the app's word for its category by id (nil for an id it
        /// doesn't know), as before.
        func kindKey(_ line: Line) -> (words: String?, key: String?) {
            if kiffWords { return (line.categoryWords, nil) }
            return (nil, Self.categoryKey(line.category))
        }

        /// A group's heading: KIFF's for it where a line carries one, else the app's own.
        func heading(_ g: Group) -> (words: String?, key: String) {
            (lines.first { $0.group == g && $0.groupWords != nil }?.groupWords, Self.titleKey(g))
        }

        init(_ lines: [Line]) { self.lines = lines }
        init(from decoder: Decoder) throws {
            struct Raw: Decodable {
                let group: String?; let category: String?; let words: String?; let groupWords: String?; let categoryWords: String?
                let folded: Bool
                let terms: [RawTerm]?
                enum CodingKeys: String, CodingKey { case group, category, words, groupWords = "group_words", categoryWords = "category_words", folded, terms }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    group = try c.decodeIfPresent(String.self, forKey: .group)
                    category = try c.decodeIfPresent(String.self, forKey: .category)
                    words = try c.decodeIfPresent(String.self, forKey: .words)
                    groupWords = try c.decodeIfPresent(String.self, forKey: .groupWords)
                    categoryWords = try c.decodeIfPresent(String.self, forKey: .categoryWords)
                    // Of another shape it's no fold: the line stays on top, and is never dropped for it.
                    folded = ((try? c.decodeIfPresent(Bool.self, forKey: .folded)) ?? nil) == true
                    // Terms of another shape are no terms: the line is drawn whole.
                    terms = (try? c.decodeIfPresent([RawTerm].self, forKey: .terms)) ?? nil
                }
            }
            struct Lenient: Decodable {
                let raw: Raw?
                init(from decoder: Decoder) throws { raw = try? Raw(from: decoder) }
            }
            let all = (try? [Lenient](from: decoder)) ?? []
            let read: [Line?] = all.map { item in
                guard let raw = item.raw, let group = raw.group.flatMap(Group.init(rawValue:)),
                      let category = raw.category?.trimmingCharacters(in: .whitespaces), !HeldCall.showsNothing(category),
                      let words = raw.words?.trimmingCharacters(in: .whitespacesAndNewlines), !HeldCall.showsNothing(words) else { return nil }
                func said(_ text: String?) -> String? {
                    text.map { CallNames.shownText($0).trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { HeldCall.showsNothing($0) ? nil : $0 }
                }
                return Line(group: group, category: category, words: words, groupWords: said(raw.groupWords), categoryWords: said(raw.categoryWords),
                            folded: raw.folded, terms: Self.terms(raw.terms, joinedAs: words))
            }
            // One line that doesn't read and none are kept: never a list with a permission missing.
            lines = read.contains { $0 == nil } ? [] : read.compactMap { $0 }
        }

        /// The groups that have a line, in the approval's order, each with its lines as served.
        var groups: [(Group, [Line])] {
            Group.allCases.compactMap { g in
                let ls = lines.filter { $0.group == g }
                return ls.isEmpty ? nil : (g, ls)
            }
        }
        var isEmpty: Bool { lines.isEmpty }

        /// A group's title, from the shared words.
        static func titleKey(_ g: Group) -> String {
            switch g {
            case .goesAhead: return "may_do.goes_ahead"
            case .asksFirst: return "may_do.asks_first"
            case .handsToYou: return "may_do.hands_to_you"
            case .cant: return "may_do.cant"
            }
        }

        /// A category's name by KIFF's id (`card.category.<id>`), with no mapping; an id KIFF adds later has no chip.
        static func categoryKey(_ id: String) -> String? {
            switch id {
            case "read": return "card.category.read"
            case "search": return "card.category.search"
            case "change": return "card.category.change"
            case "send": return "card.category.send"
            case "identity": return "card.category.identity"
            case "data_out": return "card.category.data_out"
            case "money": return "card.category.money"
            case "closed": return "card.category.closed"
            case "unclear": return "card.category.unclear"
            default: return nil
            }
        }
    }
}
