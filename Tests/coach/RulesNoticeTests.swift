import Foundation

/// A rules notice and the confirm that agrees to it (docs/coach.md, runtime `rules.ts`): the notice's `text` holds every
/// rule and is what's drawn; a confirm whose notice isn't above it with that text is never drawn, so nothing is agreed blind.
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
private let notice = #"{"type":"card","card":{"key":"s1:rules-1","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules","text":"Buys: asks you each time\nAt most 3 purchases a day (in its instructions)","lines":[{"text":"Buys: asks you each time","kept":"card"}],"rules":[{"tool":"browse_pay","over":"ask"}]}}}"#
private let confirm = #"{"type":"card","card":{"key":"s1:agree-1","session":"s1","component":{"id":"agree-1","type":"confirm","title":"Do you agree to these rules?","agrees":"rules-1","options":[{"label":"Agree","value":"agree"},{"label":"Change something","value":"change"}],"waits":"owner"}}}"#

let rulesNoticeTests: [Test] = [
    Test("a rules notice is drawn by its text, which holds every rule with its ending") {
        let rules = try must(cards(try page(notice)).first, "the notice")
        try expectEqual(rules.text, "Buys: asks you each time\nAt most 3 purchases a day (in its instructions)")
    },
    Test("a confirm that agrees to rules drawn above it is drawn; one whose notice is missing, below it or without text never is") {
        let shown = try page(notice + "," + confirm)
        let agree = try must(cards(shown).last, "the confirm")
        try expectEqual(agree.agrees, "rules-1")
        try expect(!shown.agreesBlind(agree), "its rules are above it")
        let missing = try page(confirm)
        try expect(missing.agreesBlind(try must(cards(missing).first, "the confirm")), "no notice")
        let below = try page(confirm + "," + notice)
        try expect(below.agreesBlind(try must(cards(below).first, "the confirm")), "a notice after the confirm wasn't read before it")
        let titleOnly = try page(#"{"type":"card","card":{"key":"s1:rules-1","component":{"id":"rules-1","type":"notice","title":"Its rules","lines":[{"text":"Buys: asks you each time"}]}}}"# + "," + confirm)
        try expect(titleOnly.agreesBlind(try must(cards(titleOnly).last, "the confirm")), "a notice without its text isn't its rules")
        let other = try page(notice.replacingOccurrences(of: #""type":"notice""#, with: #""type":"result""#) + "," + confirm)
        try expect(other.agreesBlind(try must(cards(other).last, "the confirm")), "only a notice is a rules notice")
        // Coach reused the id: the newest rules-1 has no text, so an older rules-1 with words doesn't unlock the Agree.
        let emptyAgain = #"{"type":"card","card":{"key":"s1:rules-1b","session":"s1","component":{"id":"rules-1","type":"notice","title":"Its rules"}}}"#
        let reused = try page(notice + "," + emptyAgain + "," + confirm)
        try expect(reused.agreesBlind(try must(cards(reused).last, "the confirm")), "the newest notice with that id is the one judged")
        // And the other way round: a newer notice with words, after an older empty one, does.
        let fixed = try page(emptyAgain + "," + notice + "," + confirm)
        try expect(!fixed.agreesBlind(try must(cards(fixed).last, "the confirm")), "the newest has its words")
        let plain = try page(confirm.replacingOccurrences(of: #""agrees":"rules-1","#, with: ""))
        try expect(!plain.agreesBlind(try must(cards(plain).first, "the confirm")), "no agrees, no check")
    },
]
