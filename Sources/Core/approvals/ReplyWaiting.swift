import Foundation

/// A taf's question that waits on its person (kiff/agents' `ask_owner` card; kiff/tafs `docs/chat.md` "A taf's question"),
/// as Home lists it (`replies_waiting`, `docs/api.md#replies-waiting`), as Android's `ReplyWaiting`: the run paused on it in
/// its chat, for a day at most. Needs you draws tafs cloud's line and its way in, which opens the taf on that chat, where a
/// typed reply or a choice answers it. Every word is tafs cloud's or the taf's own: the app reads none to decide anything.
struct ReplyWaiting: Decodable, Equatable, Identifiable {
    struct Words: Decodable, Equatable {
        /// "Which size should I order: Rae has been waiting for your answer since 11 Nov."
        var line = ""
        /// The way in: "Open".
        var open = ""

        init(line: String = "", open: String = "") { self.line = line; self.open = open }
        enum CodingKeys: String, CodingKey { case line, open }
        init(from decoder: Decoder) throws {
            guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
            func w(_ key: CodingKeys) -> String { (((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
            line = w(.line); open = w(.open)
        }
    }

    /// The taf the question is on, and its name.
    var taf = ""
    var tafName = ""
    /// The run that waits, and the chat it waits in (`session`), which Open opens.
    var run = ""
    var session = ""
    /// The card that asks.
    var card = ""
    var since = ""
    var until = ""
    var words = Words()
    var id: String { run }

    /// Listed only with its taf, run, chat and both of tafs cloud's lines: a row that can't be opened isn't drawn.
    var usable: Bool { !taf.isEmpty && !run.isEmpty && !session.isEmpty && !words.line.isEmpty && !words.open.isEmpty }

    init(taf: String = "", tafName: String = "", run: String = "", session: String = "", card: String = "", since: String = "",
         until: String = "", words: Words = Words()) {
        self.taf = taf; self.tafName = tafName; self.run = run; self.session = session; self.card = card
        self.since = since; self.until = until; self.words = words
    }

    enum CodingKeys: String, CodingKey { case taf, run, session, card, since, until, words }
    enum TafKeys: String, CodingKey { case id, name }
    /// Read leniently: one the app can't read is left out, never Home with it.
    init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else { return }
        func s(_ key: CodingKeys) -> String { ((try? c.decodeIfPresent(String.self, forKey: key)) ?? nil) ?? "" }
        run = s(.run); session = s(.session); card = s(.card); since = s(.since); until = s(.until)
        if let t = try? c.nestedContainer(keyedBy: TafKeys.self, forKey: .taf) {
            taf = ((try? t.decodeIfPresent(String.self, forKey: .id)) ?? nil) ?? ""
            tafName = ((try? t.decodeIfPresent(String.self, forKey: .name)) ?? nil) ?? ""
        }
        words = ((try? c.decodeIfPresent(Words.self, forKey: .words)) ?? nil) ?? Words()
    }

    /// Home's list as Needs you draws it: only those it can open, one per run, in tafs cloud's order (oldest first). A
    /// list that isn't one is none, never Home with it.
    static func listed<Key: CodingKey>(_ c: KeyedDecodingContainer<Key>, _ key: Key) -> [ReplyWaiting] {
        var runs = Set<String>()
        return (((try? c.decodeIfPresent([ReplyWaiting].self, forKey: key)) ?? nil) ?? []).filter { row in
            guard row.usable, !runs.contains(row.run) else { return false }
            runs.insert(row.run)
            return true
        }
    }
}
