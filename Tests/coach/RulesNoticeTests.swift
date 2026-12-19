import Foundation

/// A rules notice and the confirm that agrees to it (docs/coach.md, runtime `rules.ts`): the notice's `text` holds every
/// rule and is what's drawn; an Agree (value `agree`) is drawn only under the newest notice the card names, above it with
/// that text, so nothing is agreed blind. The card's other options are drawn as before.
private func page(_ items: String) throws -> Thread.Page {
    try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[\#(items)]}"#.utf8))
}
private func cards(_ p: Thread.Page) -> [Thread.Card] {
    p.items.compactMap { if case .card(let c, _) = $0 { return c } else { return nil } }
}
private func must(_ card: Thread.Card?, _ what: String) throws -> Thread.Card {
    guard let card else { throw Failure(description: "no \(what)") }
    return card
}
/// The values drawn on the last card of the chat.
private func drawn(_ items: String) throws -> [String] {
    let p = try page(items)
    return p.drawnOptions(try must(cards(p).last, "the confirm")).map(\.value)
}
private let notice = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Buys: asks you each time\nAt most 3 purchases a day (in its instructions)","lines":[{"text":"Buys: asks you each time","kept":"card"}],"rules":[{"tool":"browse_pay","over":"ask"}]}}}"#
private let confirm = #"{"type":"card","card":{"key":"s1:agree-1","session":"s1","component":{"id":"agree-1","type":"confirm","title":"Do you agree to these rules?","agreeable":true,"agrees":"rules-1","options":[{"label":"Agree","value":"agree"},{"label":"Change something","value":"change"}],"waits":"owner"}}}"#
private let emptyAgain = #"{"type":"card","card":{"key":"s1:rules-1b","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules"}}}"#

let rulesNoticeTests: [Test] = [
    Test("an option whose label draws nothing isn't drawn") {
        let unseen = confirm.replacingOccurrences(of: #""label":"Change something""#, with: #""label":"\u200b""#)
        try expect(unseen != confirm, "the fixture has the label")
        let card = try must(cards(try page(unseen)).first { $0.id == "agree-1" }, "the confirm")
        try expectEqual(card.options.map(\.value), ["agree"])
    },
    Test("KIFF's rows go under each rule's heading, in the rules' order, then the Cards under no rule; every line drawn without direction marks") {
        let served = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Its rules are below.","rules":[{"tool":"create_refund","title":"Refunds\u202e"},{"tool":"door_send","title":"Mail"},{"tool":"unused","title":"Nothing"}],"cards":[{"id":"c2","rule":1,"lines":["Sends mail: asks you each time"]},{"id":"c1","rule":0,"lines":["Refunds: up to \u2066€5\u2069 each"]},{"id":"c3","lines":["Looks up payments: asks you each time"]},{"id":"c4","rule":7,"lines":["Fills a page: asks you each time"]}],"rows_digest":"d1"}}}"#
        let notice = try must(cards(try page(served)).first, "the notice")
        try expectEqual(notice.noticeRows, [
            Thread.Card.RuleRows(title: "Refunds", lines: ["Refunds: up to €5 each"]),
            Thread.Card.RuleRows(title: "Mail", lines: ["Sends mail: asks you each time"]),
            Thread.Card.RuleRows(title: nil, lines: ["Looks up payments: asks you each time", "Fills a page: asks you each time"]),
        ])
        // Characters that draw nothing go too (U+200B, U+2060, U+FEFF), and a line made only of them is dropped.
        let hidden = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Its rules are below.","rules":[{"tool":"create_refund","title":"Re\u200bfunds"}],"cards":[{"id":"c1","rule":0,"lines":["Refunds:\u2060 up to\ufeff €5 each","\u200b\u2060"]}],"rows_digest":"d1"}}}"#
        try expectEqual(try must(cards(try page(hidden)).first, "the notice").noticeRows, [Thread.Card.RuleRows(title: "Refunds", lines: ["Refunds: up to €5 each"])])
        // Rows with no rules list aren't a rules notice's: none drawn, and no Agree under it.
        let ruleless = hidden.replacingOccurrences(of: #""rules":[{"tool":"create_refund","title":"Re\u200bfunds"}],"#, with: "")
        try expect(!ruleless.contains(#""rules""#), "the rules list is gone")
        try expectEqual(try must(cards(try page(ruleless)).first, "the notice").noticeRows, nil)
        try expectEqual(try drawn(ruleless + "," + confirm), ["change"])
        // No digest: Coach's own words never sit where KIFF's rows go. A lines_error of any kind (empty, or not text)
        // holds them back too.
        let undigested = hidden.replacingOccurrences(of: #","rows_digest":"d1""#, with: "")
        try expect(!undigested.contains("rows_digest"), "the digest is gone")
        try expectEqual(try must(cards(try page(undigested)).first, "the notice").noticeRows, nil)
        for error in [#""""#, #"" ""#, "true", "{}"] {
            let held = hidden.replacingOccurrences(of: #""rows_digest":"d1""#, with: #""rows_digest":"d1","lines_error":"# + error)
            try expectEqual(try must(cards(try page(held)).first, "the notice").noticeRows, nil)
        }
        let nullError = hidden.replacingOccurrences(of: #""rows_digest":"d1""#, with: #""rows_digest":"d1","lines_error":null"#)
        try expect(try must(cards(try page(nullError)).first, "the notice").noticeRows != nil, "a null lines_error is none")
    },
    Test("tafs cloud's agreeable is a lock of its own: a no, or a value that isn't a Boolean, or none at all offers no Agree") {
        let served = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Its rules are below.","rules":[{"tool":"browse_pay","title":"Buys"}],"cards":[{"id":"c1","rule":0,"lines":["Buys: asks you each time"]}],"rows_digest":"d1"}}}"#
        let bare = confirm.replacingOccurrences(of: #""agreeable":true,"#, with: "")
        func withVerdict(_ verdict: String) -> String { bare.replacingOccurrences(of: #""agrees":"rules-1","#, with: #""agrees":"rules-1","# + verdict) }
        try expect(bare.contains(#""agrees":"rules-1","#) && !bare.contains("agreeable"), "the fixture names its notice, with no verdict")
        try expectEqual(try drawn(served + "," + withVerdict(#""agreeable":true,"#)), ["agree", "change"])
        try expectEqual(try drawn(served + "," + withVerdict(#""agreeable":false,"#)), ["change"])
        try expectEqual(try drawn(served + "," + withVerdict(#""agreeable":"yes","#)), ["change"])
        try expectEqual(try drawn(served + "," + bare), ["change"])
        try expectEqual(try drawn(served + "," + withVerdict(#""agreeable":null,"#)), ["change"])
        // tafs cloud's yes never stands over rows this Mac couldn't draw.
        let unworded = served.replacingOccurrences(of: #","rows_digest":"d1""#, with: #","lines_error":"preview""#)
        try expectEqual(try drawn(unworded + "," + withVerdict(#""agreeable":true,"#)), ["change"])
    },
    Test("Agree stands only when the notice has a row for each of its rules, as tafs cloud checks at Agree") {
        func with(text: String, rules: String?) -> String {
            let rulesPart = rules.map { #","rules":"# + $0 } ?? ""
            return #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"# + text + rulesPart + "}}}"
        }
        let two = #"[{"tool":"browse_pay","over":"ask"},{"tool":"door_send","over":"ask"}]"#
        // The owner's notice: one row, two rules. Agree is held back, and the line says the rules didn't come through.
        let owner = with(text: #""Its rules are below.""#, rules: two)
        try expectEqual(try drawn(owner + "," + confirm), ["change"])
        let page1 = try page(owner + "," + confirm)
        try expect(page1.holdsBackAgree(try must(cards(page1).last, "the confirm")), "held back")
        // A row for each rule: Agree.
        try expectEqual(try drawn(with(text: #""Buys: asks you each time\nSends mail: asks you each time""#, rules: two) + "," + confirm), ["agree", "change"])
        // Rows written with "\r\n" count as tafs cloud counts them.
        try expectEqual(try drawn(with(text: #""Buys: asks you each time\r\nSends mail: asks you each time""#, rules: two) + "," + confirm), ["agree", "change"])
        // Blank rows don't count as rules.
        try expectEqual(try drawn(with(text: #""Buys: asks you each time\n \n\n""#, rules: two) + "," + confirm), ["change"])
        // A row that draws nothing isn't a rule either.
        try expectEqual(try drawn(with(text: #""Buys: asks you each time\n\u200b""#, rules: two) + "," + confirm), ["change"])
        // A taf with no tools (`rules: []`): one row that reads is enough; none isn't.
        try expectEqual(try drawn(with(text: #""It uses no tools.""#, rules: "[]") + "," + confirm), ["agree", "change"])
        try expectEqual(try drawn(with(text: #"" \n""#, rules: "[]") + "," + confirm), ["change"])
        // No rules list, or one that isn't a list: no Agree.
        for rules in [nil, #""two""#, "{}"] as [String?] {
            try expectEqual(try drawn(with(text: #""Buys: asks you each time""#, rules: rules) + "," + confirm), ["change"])
        }
    },
    Test("a rules notice is drawn by its text, which holds every rule with its ending") {
        let rules = try must(cards(try page(notice)).first, "the notice")
        try expectEqual(rules.text, "Buys: asks you each time\nAt most 3 purchases a day (in its instructions)")
        // Keys the app doesn't know, in rules[] and limits[] (run 1's notice carried title and currency): the notice is
        // still read, with its text, and its Agree stands.
        let extra = notice.replacingOccurrences(of: #""rules":[{"tool":"browse_pay","over":"ask"}]"#,
                                                with: #""rules":[{"tool":"browse_pay","over":"ask","title":"Pay","currency":"EUR","limits":[{"quantity":"count","window":"calendar_day","limit":3,"per":null,"note":"x"}]}],"lang":"en","tone":"info""#)
        let read = try must(cards(try page(extra)).first, "the notice with extra keys")
        try expectEqual(read.text, rules.text)
        try expectEqual(try drawn(extra + "," + confirm), ["agree", "change"])
    },
    Test("Agree is drawn only under the rules the card names, newest and above it with their words; its other options always") {
        // (iv) the proper pair.
        try expectEqual(try drawn(notice + "," + confirm), ["agree", "change"])
        // (i) an Agree with no agrees, even under a notice with words.
        try expectEqual(try drawn(notice + "," + confirm.replacingOccurrences(of: #""agreeable":true,"agrees":"rules-1","#, with: "")), ["change"])
        // (ii) agrees naming a notice that isn't there, or is below the card, or isn't a notice.
        try expectEqual(try drawn(confirm), ["change"])
        let below = try page(confirm + "," + notice)
        try expectEqual(below.drawnOptions(try must(cards(below).first, "the confirm")).map(\.value), ["change"])
        try expectEqual(try drawn(notice.replacingOccurrences(of: #""type":"notice""#, with: #""type":"result""#) + "," + confirm), ["change"])
        // (iii) a notice without its text.
        try expectEqual(try drawn(emptyAgain + "," + confirm), ["change"])
        // A reused id: the newest notice is the one judged, both ways.
        try expectEqual(try drawn(notice + "," + emptyAgain + "," + confirm), ["change"])
        try expectEqual(try drawn(emptyAgain + "," + notice + "," + confirm), ["agree", "change"])
        // Run 1's retry: the first agree-1 answered "Change something", then rules-1 and agree-1 shown again with the same
        // keys. The new agree-1 is judged from its own place: under the new rules-1 with words, Agree; under a new empty
        // rules-1, none, even though the first rules-1 had words.
        let answered = confirm.replacingOccurrences(of: #""card":{"key":"s1:agree-1","#, with: #""card":{"key":"s1:agree-1","answer":{"state":"answered","words":"Change something"},"#)
        let again = try page(notice + "," + answered + "," + notice + "," + confirm)
        try expectEqual(again.drawnOptions(try must(cards(again).last, "the new confirm")).map(\.value), ["agree", "change"])
        let emptyRules = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules"}}}"#
        let emptied = try page(notice + "," + answered + "," + emptyRules + "," + confirm)
        try expectEqual(emptied.drawnOptions(try must(cards(emptied).last, "the new confirm")).map(\.value), ["change"])
        // A card with no Agree is drawn as it is.
        try expectEqual(try drawn(confirm.replacingOccurrences(of: #"{"label":"Agree","value":"agree"},"#, with: "")), ["change"])
    },
    Test("under KIFF's rows, Agree stands only on every Card worded and named, and the Agree names those rows") {
        func served(_ rest: String) -> String {
            #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Its rules are below.","rules":[{"tool":"browse_pay"},{"tool":"door_send"}]"# + rest + "}}}"
        }
        let worded = #","cards":[{"id":"c1","lines":["Buys: asks you each time"]},{"id":"c2","lines":["Sends mail: asks you each time"]}],"rows_digest":"d1""#
        func digest(_ items: String) throws -> String? {
            let p = try page(items)
            return p.agreedRowsDigest(try must(cards(p).last, "the confirm"))
        }
        try expectEqual(try drawn(served(worded) + "," + confirm), ["agree", "change"])
        try expectEqual(try digest(served(worded) + "," + confirm), "d1")
        // No digest, a Card left blank, or KIFF couldn't word them: no Agree, and nothing to name.
        let undigested = worded.replacingOccurrences(of: #","rows_digest":"d1""#, with: "")
        try expectEqual(try drawn(served(undigested) + "," + confirm), ["change"])
        let blank = worded.replacingOccurrences(of: #""lines":["Sends mail: asks you each time"]"#, with: #""lines":[" "]"#)
        try expectEqual(try drawn(served(blank) + "," + confirm), ["change"])
        try expectEqual(try digest(served(blank) + "," + confirm), nil)
        try expectEqual(try drawn(served(worded + #","lines_error":"kiff_unavailable""#) + "," + confirm), ["change"])
        // A notice served as before keeps today's check, and its Agree names no rows.
        try expectEqual(try drawn(notice + "," + confirm), ["agree", "change"])
        try expectEqual(try digest(notice + "," + confirm), nil)
    },
    Test("the rules-didn't-come-through line is said only where an offered Agree is held back") {
        func holds(_ items: String) throws -> Bool {
            let p = try page(items)
            return p.holdsBackAgree(try must(cards(p).last, "the confirm"))
        }
        // Held back: no notice, a notice without its words, or an Agree with no agrees.
        try expect(try holds(confirm))
        try expect(try holds(emptyAgain + "," + confirm))
        try expect(try holds(notice + "," + confirm.replacingOccurrences(of: #""agreeable":true,"agrees":"rules-1","#, with: "")))
        // Under its notice with words: the Agree works, so nothing is said.
        try expect(!(try holds(notice + "," + confirm)))
        // A confirm that offers no Agree: nothing is held back, so nothing is said.
        try expect(!(try holds(confirm.replacingOccurrences(of: #"{"label":"Agree","value":"agree"},"#, with: ""))))
    },
]
