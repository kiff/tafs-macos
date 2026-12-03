import Foundation

/// A Card that opens a category (KIFF's `opens`, e.g. `irreversible`) or is limited to listed values (`resources`) is drawn
/// and signed only from KIFF's lines, which word them ("May do what can't be undone", "Only to: …"). This app's own lines
/// have no words for either, so without KIFF's the Card would read as less than it allows: refused on every path, before
/// the key.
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
    Test("a Card that opens a category is drawable only with KIFF's lines; one that opens nothing is as before") {
        try expect(try doorDraft(lines: true).drawable, "opens, with KIFF's lines")
        try expect(!(try doorDraft(lines: false).drawable), "opens, without KIFF's lines")
        try expect(try doorDraft(lines: false).wordsMissing, "flagged")
        try expect(try doorDraft(lines: false, opens: false, scoped: false).drawable, "opens nothing, no scope, no lines: the app's own lines")
        // A scope (who it may write to) is worded only by KIFF too: with no lines, refused, even opening nothing.
        try expect(try doorDraft(lines: false, opens: false).wordsMissing, "scoped, without KIFF's lines")
        try expect(try doorDraft(lines: true, opens: false).drawable, "scoped, with KIFF's lines")
        // A purchase rule (how it buys, how much, how often, where) is worded only by KIFF too, opening or not.
        func buying(_ extra: String) throws -> AccountClient.Draft {
            try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"dr_2","agent_id":"a","status":"draft","version":"v1","cards":[{"grants":[{"action":"browse_pay_h1","purchase":{"mode":"ask_each_time","currency":"EUR","per_purchase":500,"purchases_per_day":3}}]\#(extra)}]}"#.utf8))
        }
        try expect(try buying("").wordsMissing, "a purchase rule without KIFF's lines, even without an opening")
        try expect(try buying(#","lines":["Buys: asks you each time · up to €5 a purchase · 3 a day"]"#).drawable, "with KIFF's lines")
        // The Card in force a draft revises counts too: an opening there is drawn only from its own KIFF lines.
        let current = #","current":{"grants":[{"action":"door_send","opens":[{"class":"irreversible"}]}]}"#
        try expect(try doorDraft(lines: true, opens: false, scoped: false, current: current).wordsMissing, "the Card in force opens, unworded")
        // And the approval card in Coach doesn't draw it.
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[{"type":"card","card":{"key":"s1:ap","session":"s1","component":{"id":"ap","type":"approval","draft":"dr_1"}}}]}"#.utf8))
        guard case .card(let card, _)? = page.items.first else { throw Failure(description: "no approval card") }
        try expect(!ApprovalLines.drawsDraft(card, try doorDraft(lines: false)), "setup confirm: not drawn")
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
