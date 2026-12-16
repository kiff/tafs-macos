import Foundation

/// A switch's ⓘ sheet, in tafs cloud's words (`{title, sections: [{heading, text}]}`): what it does, why it starts as it
/// does, what could go wrong and when to use it, with the taf's own facts. tafs cloud serves it only in a language that has
/// its words, and the app draws an ⓘ only with a whole sheet: never its own words, never a half sheet.
struct SwitchSheet: Equatable {
    struct Section: Equatable {
        let heading: String
        let text: String
    }

    let title: String
    let sections: [Section]

    /// A whole sheet only: a title and at least one section, each with its heading and its text. Anything less is none.
    init?(title: String?, sections: [(heading: String?, text: String?)]) {
        guard let title = Self.filled(title) else { return nil }
        var whole: [Section] = []
        for s in sections {
            guard let heading = Self.filled(s.heading), let text = Self.filled(s.text) else { return nil }
            whole.append(Section(heading: heading, text: text))
        }
        guard !whole.isEmpty else { return nil }
        self.title = title
        self.sections = whole
    }

    private static func filled(_ s: String?) -> String? {
        guard let s, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    /// How tafs cloud serves it, read leniently: a field of the wrong type is missing, which makes the sheet not whole.
    struct Served: Decodable {
        struct Part: Decodable {
            let heading: String?
            let text: String?
            enum CodingKeys: String, CodingKey { case heading, text }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                heading = (try? c.decodeIfPresent(String.self, forKey: .heading)) ?? nil
                text = (try? c.decodeIfPresent(String.self, forKey: .text)) ?? nil
            }
        }
        let title: String?
        let sections: [Part]?
        enum CodingKeys: String, CodingKey { case title, sections }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            title = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? nil
            sections = (try? c.decodeIfPresent([Part].self, forKey: .sections)) ?? nil
        }
        var sheet: SwitchSheet? { SwitchSheet(title: title, sections: (sections ?? []).map { ($0.heading, $0.text) }) }
    }
}

extension KeyedDecodingContainer {
    /// A switch's ⓘ sheet at `key`, whole or none (`SwitchSheet`).
    func switchSheet(forKey key: Key) -> SwitchSheet? {
        ((try? decodeIfPresent(SwitchSheet.Served.self, forKey: key)) ?? nil)?.sheet
    }
}
