import Foundation

/// A Card with terms, whatever they are (an opening such as `irreversible`, listed values in `resources`, a purchase rule, or
/// a plain grant or total), is drawn and signed only from KIFF's lines, which word them ("May do what can't be undone",
/// "Only to: …"). This app words no Card, so without KIFF's the Card would read as less than it allows, or as nothing:
/// refused on every path, before the key.
private func english() throws -> Words { try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings")) }

/// A door Card: `door_send` limited to one address (`scoped`), opening `irreversible` (`opens`); with or without KIFF's lines.
private func doorDraft(lines: Bool, opens: Bool = true, scoped: Bool = true, current: String = "") throws -> AccountClient.Draft {
    let opening = opens ? #","opens":[{"class":"irreversible"}]"# : ""
    let scope = scoped ? #","resources":{"parameter":"to","values":["sandbox-operator@desk.kiff.dev"]}"# : ""
    let words = lines ? #","lines":["Send mail · Only to: sandbox-operator@desk.kiff.dev","May do what can't be undone"]"# : ""
    let json = #"{"id":"dr_1","agent_id":"a","status":"draft","version":"v7","cards":[{"grants":[{"action":"door_send"\#(scope)\#(opening)}]\#(words)\#(current)}]}"#
    return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

let cardWordsMissingTests: [Test] = [
    Test("a Card with terms is drawable only with KIFF's lines, whatever the terms; one with no terms draws empty") {
        try expect(try doorDraft(lines: true).drawable, "opens, with KIFF's lines")
        try expect(!(try doorDraft(lines: false).drawable), "opens, without KIFF's lines")
        try expect(try doorDraft(lines: false).wordsMissing, "flagged")
        // A plain grant, opening nothing and limited to nothing, is a term too: with no lines, refused and drawn as unread.
        let plain = try doorDraft(lines: false, opens: false, scoped: false)
        try expect(plain.wordsMissing && !plain.drawable, "a plain grant, without KIFF's lines")
        try expect(try doorDraft(lines: true, opens: false, scoped: false).drawable, "a plain grant, with KIFF's lines")
        // So is a total alone; a Card with neither grants nor totals has nothing to word, and draws empty.
        func oneCard(_ body: String) throws -> AccountClient.Draft {
            try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"dr_3","agent_id":"a","status":"draft","version":"v1","cards":[\#(body)]}"#.utf8))
        }
        try expect(try oneCard(#"{"aggregates":[{"quantity":"count","limit":20,"window":"calendar_day"}]}"#).wordsMissing, "a total, without KIFF's lines")
        try expect(try oneCard(#"{"grants":[{"action":"x"}],"lines":[]}"#).wordsMissing, "an empty list is no lines")
        // Decided on the lines as drawn: blank lines, or lines of direction marks alone, are no lines.
        try expect(try oneCard(#"{"grants":[{"action":"x"}],"lines":["  ",""]}"#).wordsMissing, "blank lines only: refused")
        try expect(try oneCard(#"{"grants":[{"action":"x"}],"lines":["\u202e\u2066"]}"#).wordsMissing, "direction marks only: refused")
        // Characters that draw nothing are no line either (zero-width space, word joiner, byte-order mark), so the Card is
        // unworded and never drawn or signed; one inside a real line keeps the line.
        let invisible = try oneCard(#"{"grants":[{"action":"x"}],"lines":["\u200b","\u2060\ufeff"]}"#)
        try expect(invisible.wordsMissing && !invisible.drawable, "characters that draw nothing only: refused")
        try expect(try oneCard(#"{"grants":[{"action":"x"}],"lines":["Refund\u200b up to €50"]}"#).drawable, "a real line with one inside: drawn")
        let mixed = try oneCard(#"{"grants":[{"action":"x"}],"lines":["Refund up to €50"," "]}"#)
        try expect(mixed.drawable && mixed.lines() == ["Refund up to €50"], "a real line beside a blank one: drawn, the blank dropped")
        let bare = try oneCard(#"{"grants":[],"aggregates":[]}"#)
        try expect(bare.drawable && bare.lines().isEmpty, "no terms, no lines: drawn empty")
        try expect(try oneCard("{}").drawable, "no keys at all: drawn empty")
        // A scope (who it may write to) is worded only by KIFF too: with no lines, refused, even opening nothing.
        try expect(try doorDraft(lines: false, opens: false).wordsMissing, "scoped, without KIFF's lines")
        try expect(try doorDraft(lines: true, opens: false).drawable, "scoped, with KIFF's lines")
        // A purchase rule (how it buys, how much, how often, where) is worded only by KIFF too, opening or not.
        func buying(_ extra: String) throws -> AccountClient.Draft {
            try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"dr_2","agent_id":"a","status":"draft","version":"v1","cards":[{"grants":[{"action":"browse_pay_h1","purchase":{"mode":"ask_each_time","currency":"EUR","per_purchase":500,"purchases_per_day":3}}]\#(extra)}]}"#.utf8))
        }
        try expect(try buying("").wordsMissing, "a purchase rule without KIFF's lines, even without an opening")
        try expect(try buying(#","lines":["Buys: asks you each time · up to €5 a purchase · 3 a day"]"#).drawable, "with KIFF's lines")
        // The Card in force a draft revises, and one it retires, count too: drawn only from their own KIFF lines.
        let current = #","current":{"grants":[{"action":"door_send","opens":[{"class":"irreversible"}]}]}"#
        try expect(try doorDraft(lines: true, opens: false, scoped: false, current: current).wordsMissing, "the Card in force opens, unworded")
        let plainNow = #","current":{"grants":[{"action":"door_send"}]}"#
        try expect(try doorDraft(lines: true, opens: false, scoped: false, current: plainNow).wordsMissing, "the Card in force, unworded")
        let retired = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"dr_4","agent_id":"a","status":"draft","version":"v1","cards":[],"retires":[{"id":"c9","current":{"grants":[{"action":"files.delete"}]}}]}"#.utf8))
        try expect(retired.wordsMissing, "a retired Card, unworded")
        // And the approval card in Coach doesn't draw it.
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[{"type":"card","card":{"key":"s1:ap","session":"s1","component":{"id":"ap","type":"approval","draft":"dr_1"}}}]}"#.utf8))
        guard case .card(let card, _)? = page.items.first else { throw Failure(description: "no approval card") }
        try expect(!ApprovalLines.drawsDraft(card, try doorDraft(lines: false)), "setup confirm: not drawn")
        try expect(!ApprovalLines.drawsDraft(card, plain), "a plain grant without lines: not drawn")
        try expect(ApprovalLines.drawsDraft(card, try doorDraft(lines: true)), "setup confirm: drawn from KIFF's lines")
    },
    Test("a version switch to a Card that opens without KIFF's lines is refused before the key, and the switch dropped", awaiting: {
        let words = try english()
        var did: [String] = []
        let sw = try AccountClient.decoder.decode(TafVersions.Switching.self, from: Data(#"{"n":4,"draft":"dr_1","at":"2026-11-24T01:00:00Z"}"#.utf8))
        for lines in [false, true] {
            did = []
            let read = try doorDraft(lines: lines)
            let done = await VersionSwitch.use(taf: "taf-1", n: 4, shownDraft: "v7", words: words,
                                               begin: { TafVersions.Begun(switching: sw, stoppedWords: nil) },
                                               readDraft: { _ in read },
                                               sign: { _ in did.append("sign"); return "a1" },
                                               tapConfirm: { _ in did.append("tap") },
                                               confirm: { _ in did.append("key"); return Data(#"{"status":"confirmed"}"#.utf8) },
                                               cancel: { did.append("cancel") },
                                               makeLive: { _ in did.append("live") })
            if lines {
                guard case .live = done else { throw Failure(description: "with lines: \(done)") }
                try expectEqual(did, ["key", "live"])
            } else {
                guard case .failed(let why) = done else { throw Failure(description: "without lines: \(done)") }
                try expectEqual(why, words("version.card_not_read", ["why": words("approval.card_words_missing")]))
                try expectEqual(did, ["cancel"])
            }
        }
    }),
    Test("a trial of a Card that opens without KIFF's lines is refused before the key", awaiting: {
        let words = try english()
        for lines in [false, true] {
            var signed = false
            let read = try doorDraft(lines: lines)
            let done = await Trials.start(n: 3, shownDraft: "v7", words: words, makeDraft: { "dr_1" }, readDraft: { _ in read },
                                          confirm: { _ in signed = true; return Data(#"{"status":"trying"}"#.utf8) },
                                          open: { _ in throw Failure(description: "stop after the key") })
            try expectEqual(signed, lines)
            if !lines {
                guard case .failed(let why) = done else { throw Failure(description: "without lines: \(done)") }
                try expectEqual(why, words("version.trial.card_not_read", ["n": words.number(3), "why": words("approval.card_words_missing")]))
            }
        }
    }),
]
