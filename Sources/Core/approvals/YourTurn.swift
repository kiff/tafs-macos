import Foundation

/// A step a taf handed its owner in planque's hosted browser (`your_turns` on `GET /v1/home`; tafs docs/approvals.md, "Your
/// turn"), or a send the hosted browser held for the person (`held_sends`), as the iPhone's and Android's `YourTurn`: the
/// connection and hand, the site, and tafs cloud's words. The owner does it in planque's live view, asked for fresh and
/// signed on each Open. Every word is tafs cloud's; one without the words its kind needs is left out, never worded here.
struct YourTurn: Decodable, Equatable, Identifiable {
    /// `turn` for a handed step; `send` for a held send, or `send_not_shown` for one planque couldn't show.
    let kind: String
    /// The Home list it came in, as Needs you's order names it: `your_turns`, or `held_sends` for a send held.
    var list = "your_turns"
    let grant: String
    let hand: String
    let site: String
    let words: Words

    var id: String { hand }
    /// A held send planque couldn't show: tafs cloud's line and OK only, which puts it off.
    var notShown: Bool { kind == "send_not_shown" }

    /// "Your turn on {site}", the taf's ask in quotes, "Open until {HH:MM}", Open and Not now; a held send's line; and the
    /// OK of one planque couldn't show.
    struct Words: Equatable {
        let title: String
        var ask: String? = nil
        var line: String? = nil
        var until: String? = nil
        var open: String? = nil
        var notNow: String? = nil
        var ok: String? = nil
    }

    fileprivate enum WordKeys: String, CodingKey { case title, ask, line, until, open, notNow = "not_now", ok }
    enum CodingKeys: String, CodingKey { case kind, grant, hand, site, words }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = ((try? c.decodeIfPresent(String.self, forKey: .kind)) ?? nil) ?? "turn"
        func text(_ s: String?) -> String? { s.flatMap(BrowserWays.shown) }
        guard let grant = text((try? c.decodeIfPresent(String.self, forKey: .grant)) ?? nil),
              let hand = text((try? c.decodeIfPresent(String.self, forKey: .hand)) ?? nil) else {
            throw DecodingError.dataCorruptedError(forKey: .hand, in: c, debugDescription: "no connection or hand")
        }
        self.grant = grant
        self.hand = hand
        site = text((try? c.decodeIfPresent(String.self, forKey: .site)) ?? nil) ?? ""
        let w = try c.nestedContainer(keyedBy: WordKeys.self, forKey: .words)
        func word(_ key: WordKeys) -> String? { text((try? w.decodeIfPresent(String.self, forKey: key)) ?? nil) }
        guard let title = word(.title) else {
            throw DecodingError.dataCorruptedError(forKey: .words, in: c, debugDescription: "no title")
        }
        let words = Words(title: title, ask: word(.ask), line: word(.line), until: word(.until), open: word(.open),
                          notNow: word(.notNow), ok: word(.ok))
        // Each kind's buttons, in tafs cloud's words: a step and a held send need Open and Not now, one planque couldn't
        // show needs its OK. Any other kind, or one without its buttons, is left out.
        switch kind {
        case "turn", "send":
            guard words.open != nil, words.notNow != nil else {
                throw DecodingError.dataCorruptedError(forKey: .words, in: c, debugDescription: "no Open or Not now")
            }
        case "send_not_shown":
            guard words.ok != nil else {
                throw DecodingError.dataCorruptedError(forKey: .words, in: c, debugDescription: "no OK")
            }
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "a kind this app doesn't draw")
        }
        self.words = words
    }

    /// Home's list, each read on its own: one that doesn't read is left out, never the rest.
    static func listed<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ key: K) -> [YourTurn] {
        (((try? c.decodeIfPresent([LenientYourTurn].self, forKey: key)) ?? nil) ?? []).compactMap(\.item)
    }
}

/// One of Home's Your turns, read without failing the list.
private struct LenientYourTurn: Decodable {
    let item: YourTurn?
    init(from decoder: Decoder) throws { item = try? YourTurn(from: decoder) }
}
