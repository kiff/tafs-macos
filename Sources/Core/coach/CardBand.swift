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
        /// What's left and the most, for the meter, with KIFF's word that it read them (`status`, `ok`): one kept for each item, or
        /// one that couldn't be read, has no single rest and draws no meter.
        let left: Int64?
        let most: Int64?
        let status: String?
        let card: String?
        enum CodingKeys: String, CodingKey { case leftWords = "left_words", ofWords = "of_words", left = "remaining", most = "limit", status, card }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            leftWords = CardBand.text(c, .leftWords)
            ofWords = CardBand.text(c, .ofWords)
            left = (try? c.decodeIfPresent(Int64.self, forKey: .left)) ?? nil
            most = (try? c.decodeIfPresent(Int64.self, forKey: .most)) ?? nil
            status = CardBand.text(c, .status)
            card = CardBand.text(c, .card)
        }
        /// How much is left, 0 to 1, for the meter: only where KIFF read it (`status` `ok`), says what's left in words, and what's left
        /// stands within the most, as Windows draws it.
        var share: Double? {
            guard status == "ok", leftWords != nil, let left, let most, most > 0, left >= 0, left <= most else { return nil }
            return Double(left) / Double(most)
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
    /// The groups drawn on top, and what KIFF folded under Details (`MayDoLines.topGroups`, `foldedWords`).
    var topGroups: [(AccountClient.Draft.MayDoLines.Group, [AccountClient.Draft.MayDoLines.Line])] { lines.topGroups }
    var foldedWords: [String] { lines.foldedWords }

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
