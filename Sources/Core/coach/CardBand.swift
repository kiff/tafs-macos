import Foundation

/// What a taf may do by all its Cards in force, as KIFF says it (`GET /v1/me/agents/{agent}/card-lines?include=use`): the lines
/// by category, the sentences KIFF says only where they're so, and each limit with what's left of it in words. Drawn on the Card
/// tab as the owner chose it, "Your hands, then its own" (design/card-tab-three-ways, drawing B). Nothing here is worked out by the
/// app: a sentence KIFF didn't send is no sentence, and a list it couldn't draw says why, never that nothing asks.
struct CardBand: Decodable, Equatable {
    /// The lines by category, each in KIFF's words; empty where KIFF drew none (see `unread`).
    let lines: AccountClient.Draft.MayDoLines
    /// "Nothing asks you first." or, where KIFF's own stop would ask, the sentence that says so; nil where something asks.
    let asksNone: String?
    /// "In its apps it only reads: it sends, changes and pays nothing there."; nil where it doesn't only read.
    let onlyReads: String?
    /// Each limit of its Cards, in their order.
    let limits: [Limit]
    /// How many Cards are in force; 0 is a taf with none, which says so plainly.
    let cards: Int
    /// Why KIFF drew no lines (`not_read`, `not_worded`, `not_gateway`), with its sentence; nil where it drew them.
    let unread: String?
    let unreadWords: String?

    /// One limit as KIFF counts it now.
    struct Limit: Decodable, Equatable {
        /// "14 of 20 left today": KIFF's alone, and none where there's no one rest to show.
        let leftWords: String?
        /// Of what it is, the Card's own line for it: none on KIFF's own ceiling.
        let ofWords: String?
        /// What's used and the most, for the bar; the bar is drawn only with both and words to stand beside it.
        let used: Int64?
        let most: Int64?
        let card: String?
        enum CodingKeys: String, CodingKey { case leftWords = "left_words", ofWords = "of_words", used, most = "limit", card }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            leftWords = CardBand.text(c, .leftWords)
            ofWords = CardBand.text(c, .ofWords)
            used = (try? c.decodeIfPresent(Int64.self, forKey: .used)) ?? nil
            most = (try? c.decodeIfPresent(Int64.self, forKey: .most)) ?? nil
            card = CardBand.text(c, .card)
        }
        /// How full it is, 0 to 1, only where KIFF says what's left in words and the figures read.
        var share: Double? {
            guard leftWords != nil, let used, let most, most > 0, used >= 0 else { return nil }
            return min(1, Double(used) / Double(most))
        }
    }

    enum CodingKeys: String, CodingKey {
        case lines = "category_lines", asksNone = "asks_none", onlyReads = "only_reads", limits, cards, unread, unreadWords = "unread_words"
    }
    private struct LenientLimit: Decodable {
        let limit: Limit?
        init(from decoder: Decoder) throws { limit = try? Limit(from: decoder) }
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lines = ((try? c.decodeIfPresent(AccountClient.Draft.MayDoLines.self, forKey: .lines)) ?? nil) ?? .init([])
        asksNone = Self.text(c, .asksNone)
        onlyReads = Self.text(c, .onlyReads)
        limits = (((try? c.decodeIfPresent([LenientLimit].self, forKey: .limits)) ?? nil) ?? []).compactMap(\.limit)
        cards = ((try? c.decodeIfPresent(Int.self, forKey: .cards)) ?? nil) ?? 0
        unread = Self.text(c, .unread)
        unreadWords = Self.text(c, .unreadWords)
    }

    /// Lines sent that this app couldn't all read are drawn as none (MayDoLines reads whole or not at all): the tab says it
    /// couldn't read them, and never that nothing asks.
    var linesUnread: Bool { cards > 0 && lines.isEmpty }

    /// Its lines by group, in the approval's order.
    var groups: [(AccountClient.Draft.MayDoLines.Group, [AccountClient.Draft.MayDoLines.Line])] { lines.groups }

    fileprivate static func text<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> String? {
        let s = ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return s.isEmpty || HeldCall.showsNothing(s) ? nil : s
    }
}

extension AccountClient {
    /// What `agent` may do by all its Cards in force, with what's left of each limit (`include=use`), in its chat's language.
    func cardBand(agent: String) async throws -> CardBand {
        try read(try await send("GET", "/v1/me/agents/\(CloudClient.escaped(agent))/card-lines?include=use"))
    }
}
