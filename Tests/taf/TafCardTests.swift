import Foundation

let tafWithCards = #"""
{"tafs":[{"id":"taf-1","name":"Unanswered emails","kiff_agent":"a1","color":0,"state":"idle","next_run_words":"Next run Mon 09:00","job_summary":"Every weekday at 9, lists inbox emails you haven't answered.",
  "card":{"ids":["c1"],"active":true,"cards":[
    {"id":"c1","title":"List inbox conversations","environment":"","live":true,"active":true,"expires":null,
     "rules":[{"action":"mail.list","label":"List inbox conversations","outside":"refuse","count_per_window":200,"window":"calendar_day","window_words":{"each":"a day","now":"today"}},
              {"action":"mail.me","label":"Read my mail address","outside":"hold","window":"calendar_day"},
              {"action":"mail.send","label":"Send a reply","outside":"ask_the_moon"}],
     "total":null,"calls":{"limit":200,"used":1,"remaining":199,"window":"calendar_day","window_words":{"each":"a day","now":"today"}}},
    {"id":"c2","title":"Refunds","rules":[],"total":{"limit":{"minor":200000,"unit":"EUR","scale":2},"used":{"minor":4000,"unit":"EUR","scale":2},"remaining":{"minor":196000,"unit":"EUR","scale":2},"window":"calendar_day","window_words":{"each":"a day","now":"today"}}},
    {"title":"no id"}
  ]}}]}
"""#

private let cardEnglish = (try? Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))) ?? Words(language: "en", lines: [:])
private let cardArabic = (try? Words(language: "ar", folder: URL(fileURLWithPath: ".shared/app/strings"))) ?? Words(language: "ar", lines: [:])

private func cards() throws -> [TafCard] {
    try AccountClient.decoder.decode(Home.Page.self, from: Data(tafWithCards.utf8)).tafs[0].cards
}

let tafCardTests: [Test] = [
    Test("a Card in force carries KIFF's own lines when sent, one group per Card when several show as one; none means the rules") {
        func card(_ extra: String) throws -> TafCard {
            try AccountClient.decoder.decode(TafCard.self, from: Data(#"{"id":"c1","title":"Buys at the shop","active":true,"rules":[{"label":"Pay a checkout","outside":"refuse"}]\#(extra)}"#.utf8))
        }
        // As signed: the purchase rule the app's own rule words can't say.
        let one = try card(#","lines":["May move money","Buys: asks you each time · up to €5 a purchase · €15 a day · 3 a day",""]"#)
        try expectEqual(one.kiffLines, [["May move money", "Buys: asks you each time · up to €5 a purchase · €15 a day · 3 a day"]])
        // A draft's several Cards shown as one: each Card's own lines, never merged, in the order of `ids`.
        let grouped = try card(#","ids":["a","b"],"cards":[{"id":"b","lines":["1 purchase a day"]},{"id":"a","lines":["1 purchase a day"]}]"#)
        try expectEqual(grouped.kiffLines, [["1 purchase a day"], ["1 purchase a day"]])
        // One Card of the group unworded: none is drawn in KIFF's words, so no Card's limits hide behind another's block.
        let partial = try card(#","ids":["a","b"],"cards":[{"id":"a","lines":["1 purchase a day"]},{"id":"b","lines":[]}]"#)
        try expectEqual(partial.kiffLines, [])
        let missing = try card(#","ids":["a","b"],"cards":[{"id":"a","lines":["1 purchase a day"]}]"#)
        try expectEqual(missing.kiffLines, [])
        // `cards` with no `ids`: not a group, and a single Card reads only its own lines.
        try expectEqual(try card(#","cards":[{"id":"a","lines":["1 purchase a day"]}]"#).kiffLines, [])
        // KIFF sent none: the rules are drawn as before.
        try expectEqual(try card("").kiffLines, [])
        try expectEqual(try card(#","lines":[]"#).kiffLines, [])
        try expectEqual(try card("").rules.map(\.label), ["Pay a checkout"])
    },
    Test("a taf's Cards are read with their rules and what is left, and a Card that doesn't read is left out") {
        let page = try AccountClient.decoder.decode(Home.Page.self, from: Data(tafWithCards.utf8))
        try expectEqual(page.tafs[0].tafID, "taf-1")
        let all = page.tafs[0].cards
        try expectEqual(all.map(\.id), ["c1", "c2"])
        try expectEqual(all[0].rules.map(\.label), ["List inbox conversations", "Read my mail address", "Send a reply"])
        try expectEqual(all[0].rules[0].countPerWindow, 200)
        try expectEqual(all[0].rules[0].each, "a day")
        try expectEqual(all[0].rules.map(\.outside), [.refuse, .hold, .unknown])
        try expectEqual(all[0].expires, nil)
        // A Card may have no rules at all: it reads, with none.
        try expectEqual(all[1].rules, [])
        try expectEqual(all[1].active, true)
    },
    Test("the Card's figure is what's left as KIFF serves it (remaining), never the limit less what was used") {
        let all = try cards()
        try expectEqual(all[0].figure(cardEnglish), .calls(left: 199, limit: 200, window: "today"))
        guard case .money(let left, let limit, let window)? = all[1].figure(cardEnglish) else { throw Failure(description: "no money figure") }
        try expectEqual(left.minor, 196_000)
        try expectEqual(limit.minor, 200_000)
        try expectEqual(window, "today")
        // KIFF's figure as sent, where it isn't the limit less the use (refused calls still counted, extra room).
        let served = #"{"id":"c","title":"t","calls":{"limit":200,"used":10,"remaining":150,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(served.utf8)).figure(cardEnglish), .calls(left: 150, limit: 200, window: "today"))
        let room = #"{"id":"c","title":"t","total":{"limit":{"minor":1000,"unit":"EUR","scale":2},"used":{"minor":0,"unit":"EUR","scale":2},"remaining":{"minor":1500,"unit":"EUR","scale":2},"window":"calendar_day"}}"#
        guard case .money(let roomLeft, _, _)? = try JSONDecoder().decode(TafCard.self, from: Data(room.utf8)).figure(cardEnglish) else { throw Failure(description: "extra room's figure") }
        try expectEqual(roomLeft.minor, 1500)
    },
    Test("no figure is shown when KIFF served none, one below zero, or one in another unit or scale") {
        // A use without KIFF's figure is never worked out into one.
        let usedOnly = #"{"id":"c","title":"t","calls":{"limit":200,"used":1,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(usedOnly.utf8)).figure(cardEnglish), nil)
        let below = #"{"id":"c","title":"t","calls":{"limit":200,"used":1,"remaining":-5,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(below.utf8)).figure(cardEnglish), nil)
        let otherScale = #"{"id":"c","title":"t","total":{"limit":{"minor":1000,"unit":"EUR","scale":2},"remaining":{"minor":10,"unit":"EUR","scale":0},"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(otherScale.utf8)).figure(cardEnglish), nil)
        let unknown = #"{"id":"c","title":"t","calls":{"limit":200,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(unknown.utf8)).figure(cardEnglish), nil)
        let mixed = #"{"id":"c","title":"t","total":{"limit":{"minor":1000,"unit":"EUR","scale":2},"used":{"minor":100,"unit":"USD","scale":2},"remaining":{"minor":900,"unit":"USD","scale":2},"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(mixed.utf8)).figure(cardEnglish), nil)
        // A money Card whose money use is unknown says nothing, even with its calls known.
        let moneyUnknown = #"{"id":"c","title":"t","total":{"limit":{"minor":200000,"unit":"EUR","scale":2},"used":null,"window":"calendar_day"},"calls":{"limit":40,"used":1,"remaining":39,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(moneyUnknown.utf8)).figure(cardEnglish), nil)
        let moneyMixed = #"{"id":"c","title":"t","total":{"limit":{"minor":1000,"unit":"EUR","scale":2},"used":{"minor":100,"unit":"USD","scale":2},"remaining":{"minor":900,"unit":"USD","scale":2},"window":"calendar_day"},"calls":{"limit":40,"used":1,"remaining":39,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(moneyMixed.utf8)).figure(cardEnglish), nil)
        // Past its limit KIFF says 0 left, never below.
        let over = #"{"id":"c","title":"t","calls":{"limit":10,"used":14,"remaining":0,"window":"calendar_day"}}"#
        // KIFF's window with no words from tafs cloud still reads, in the app's own words.
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(over.utf8)).figure(cardEnglish), .calls(left: 0, limit: 10, window: "today"))
    },
    Test("a window KIFF names reads in the app's own words, whatever language tafs cloud wrote; one it doesn't know keeps tafs cloud's") {
        let all = try cards()
        // tafs cloud sent English ("today", "a day"); the Arabic app reads its own.
        try expectEqual(all[0].figure(cardArabic), .calls(left: 199, limit: 200, window: "اليوم"))
        try expect(all[0].rules[0].summary(cardArabic).contains("في اليوم") && !all[0].rules[0].summary(cardArabic).contains("a day"), all[0].rules[0].summary(cardArabic))
        for (raw, each, now) in [("calendar_day", "في اليوم", "اليوم"), ("week", "في الأسبوع", "هذا الأسبوع"), ("month", "في الشهر", "هذا الشهر"),
                                 ("rolling_24h", "في أي 24 ساعة", "في آخر 24 ساعة"), ("rolling_7d", "في أي 7 أيام", "في آخر 7 أيام"),
                                 ("rolling_1h", "في أي ساعة", "في آخر ساعة"), ("lifetime", "إجمالًا", "حتى الآن"), ("day", "في اليوم", "اليوم")] {
            try expectEqual(CardWindow.each(raw, cardArabic), each)
            try expectEqual(CardWindow.now(raw, cardArabic), now)
        }
        // A window the app doesn't know keeps tafs cloud's words.
        let other = #"{"id":"c","title":"t","calls":{"limit":10,"used":1,"remaining":9,"window":"fortnight","window_words":{"each":"a fortnight","now":"this fortnight"}}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(other.utf8)).figure(cardArabic), .calls(left: 9, limit: 10, window: "this fortnight"))
    },
    Test("money is written as its language writes it, whole amounts without zeros") {
        try expectEqual(TafCard.Amount(minor: 196_000, unit: "EUR", scale: 2).written(language: "en"), "€1,960")
        try expectEqual(TafCard.Amount(minor: 1250, unit: "EUR", scale: 2).written(language: "en"), "€12.50")
        try expectEqual(TafCard.Amount(minor: 8000, unit: "USD", scale: 2).written(language: "en_US"), "$80")
        try expectEqual(TafCard.Amount(minor: 42, unit: nil, scale: 0).written(language: "en"), "42")
        try expectEqual(TafCard.Amount(minor: 300, unit: "points", scale: 0).written(language: "en"), "300 points")
    },
    Test("a Card's one line is what is left of its money, else of its calls, and nothing without a figure") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let all = try cards()
        try expectEqual(all[1].line(words), "€1,960 left today of €2,000")
        try expectEqual(all[0].line(words), "199 calls left today of 200")
        let unknown = #"{"id":"c","title":"t","calls":{"limit":200,"window":"calendar_day"}}"#
        try expectEqual(try JSONDecoder().decode(TafCard.self, from: Data(unknown.utf8)).line(words), nil)
    },
    Test("a rule's limits read as the iPad's summary, held or refused above them, with the extra room apart") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        func rule(_ json: String) throws -> TafCard.Rule { try JSONDecoder().decode(TafCard.Rule.self, from: Data(json.utf8)) }
        let eur = { (minor: Int) in #"{"minor":\#(minor),"unit":"EUR","scale":2}"# }
        let held = try rule(#"{"label":"Refunds","outside":"hold","per_action":\#(eur(15000)),"per_window":\#(eur(200000)),"count_per_window":20,"window_words":{"each":"a day","now":"today"}}"#)
        try expectEqual(held.summary(words), "up to €150 each; more asks you first · €2,000 in total a day, then it asks you · 20 calls a day, then it asks you")
        try expectEqual(held.eachFact(words), "up to €150 each; more asks you first")
        let refused = try rule(#"{"label":"Pay","outside":"refuse","per_action":\#(eur(10000)),"per_window":\#(eur(100000)),"count_per_window":1,"window_words":{"each":"a day"}}"#)
        try expectEqual(refused.summary(words), "≤ €100 each · €1,000 a day · 1 call a day")
        let asksEach = try rule(#"{"label":"Read","outside":"hold","count_per_window":0,"window_words":{"each":"a day"}}"#)
        try expectEqual(asksEach.summary(words), "Each call asks you first")
        // The Card's own total, and the extra room apart: never one sum.
        let room = try rule(#"{"label":"Refunds","outside":"hold","per_window":\#(eur(230000)),"extra_room":\#(eur(30000)),"base_limit":\#(eur(200000)),"window_words":{"each":"a day","now":"today"}}"#)
        try expectEqual(room.summary(words), "€2,000 in total a day, then it asks you · +€300 extra room today")
        // Room with no base: per_window already holds it, so it is said once, never twice.
        let roomOnly = try rule(#"{"label":"Refunds","outside":"hold","per_window":\#(eur(230000)),"extra_room":\#(eur(30000)),"window_words":{"each":"a day","now":"today"}}"#)
        try expectEqual(roomOnly.summary(words), "€2,300 in total a day, then it asks you")
        try expectEqual(try rule(#"{"label":"x","outside":"hold"}"#).summary(words), "")
    },
    Test("a taf's state chip is the iPad's: its shared word and tone, none for a word unknown; a taf needing you shows its line") {
        try expectEqual(TafState.chip(state: "working", attention: false)?.key, "taf.state.working")
        try expectEqual(TafState.chip(state: "working", attention: false)?.tone, .ok)
        try expect(TafState.chip(state: "working", attention: true) == nil, "a working taf that needs you shows no chip")
        try expectEqual(TafState.chip(state: "waiting", attention: true)?.tone, .amber)
        try expectEqual(TafState.chip(state: "idle", attention: false)?.key, "taf.state.ready")
        try expectEqual(TafState.chip(state: "paused", attention: false)?.tone, .soft)
        try expectEqual(TafState.chip(state: "stopped", attention: false)?.tone, .no)
        try expectEqual(TafState.chip(state: "halted", attention: false)?.key, "taf.state.halted")
        try expect(TafState.chip(state: "sleeping", attention: false) == nil, "an unknown word shows no chip")
        // "Working" only while a run is open: tafs cloud's `work.status` (work.ts) says so; `state` says only that it's on.
        // Between runs the head shows tafs cloud's own `work.line`.
        try expectEqual(TafState.head(state: "working", attention: false, workStatus: "working", workLine: "Running now"),
                        .chip(key: "taf.state.working", tone: .ok))
        try expectEqual(TafState.head(state: "working", attention: false, workStatus: "idle", workLine: "Next run Thu 19:00"),
                        .line("Next run Thu 19:00"))
        try expectEqual(TafState.head(state: "working", attention: false, workStatus: "idle", workLine: " "),
                        .chip(key: "taf.state.ready", tone: .soft))
        try expectEqual(TafState.head(state: "working", attention: false, workStatus: nil, workLine: nil),
                        .chip(key: "taf.state.working", tone: .ok))
        // Flagged by tafs cloud (`work.attention`): its line, never a chip (kiff/tafs `docs/api.md`); with no line, nothing.
        try expectEqual(TafState.head(state: "working", attention: true, workStatus: "idle", workLine: "Outlook needs you to sign in again"),
                        .line("Outlook needs you to sign in again"))
        try expect(TafState.head(state: "working", attention: true, workStatus: "idle", workLine: " ") == nil, "needing you shows no chip")
        try expectEqual(TafState.head(state: "paused", attention: false, workStatus: "idle", workLine: "Paused"),
                        .chip(key: "taf.state.paused", tone: .soft))
        // Every chip's word is a shared line.
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        for state in ["working", "waiting", "idle", "paused", "stopped", "revoked", "halted"] {
            guard let key = TafState.chip(state: state, attention: false)?.key else { throw Failure(description: state) }
            try expect(words(key) != key, key)
        }
    },
]

/// The lines under a Card, as the iPad's (TafDetailView.swift:405-446): each item's totals, what's pending for a live
/// and active Card, and why its total has no currency.
let tafCardLinesTests: [Test] = [
    Test("a Card reads each item's totals, what's pending (live and active only) and why it has no currency") {
        let json = #"""
        {"id":"c1","title":"Refunds","active":true,"live":true,"rules":[],
         "total":{"limit":{"minor":5000,"unit":"EUR","scale":2},"used":{"minor":100,"unit":"EUR","scale":2},"pending_text":"€1 pending: a refusal counts until KIFF confirms","unit_words":" "},
         "calls":{"limit":10,"used":2,"pending_text":"  "},
         "each_item":["1 call in any 7 days for each invoice id","  "]}
        """#
        let card = try JSONDecoder().decode(TafCard.self, from: Data(json.utf8))
        try expectEqual(card.eachItem, ["1 call in any 7 days for each invoice id"])
        try expectEqual(card.pending, ["€1 pending: a refusal counts until KIFF confirms"])
        try expectEqual(card.unitWords, nil)
        try expectEqual(card.countsForReal, true)
        let test = try JSONDecoder().decode(TafCard.self, from: Data(#"{"id":"c2","title":"T","active":true,"rules":[],"total":{"limit":{"minor":1,"scale":0},"unit_words":"Its currency comes from Stripe, which isn't connected."}}"#.utf8))
        try expectEqual(test.live, false)
        try expectEqual(test.countsForReal, false)
        try expectEqual(test.unitWords, "Its currency comes from Stripe, which isn't connected.")
        try expectEqual(test.eachItem, [])
    },
]

let tafScrollFoldTests: [Test] = [
    Test("a taf's header line folds once its chat has scrolled down a step, and comes back a step up") {
        var fold = ScrollFold()
        try expectEqual(fold.moved(to: 0), nil)
        try expectEqual(fold.moved(to: -10), nil)
        try expectEqual(fold.moved(to: -30), true)
        // A wobble under a step from the new mark says nothing.
        try expectEqual(fold.moved(to: -20), nil)
        try expectEqual(fold.moved(to: -60), true)
        try expectEqual(fold.moved(to: -30), false)
        try expectEqual(fold.mark, -30)
    },
]

