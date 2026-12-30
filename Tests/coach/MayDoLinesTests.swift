import Foundation

/// A draft's lines as KIFF serves them (`category_lines`, design/card-lines.md, cloud#733), read whole or not at all and
/// grouped in the approval's order (design/card-lines-apple-mockup), as the iPhone's CardLinesTests.
private func draft(_ lines: String, key: String = "category_lines") throws -> AccountClient.Draft {
    let json = #"{"id":"d1","agent_id":"a1","status":"draft","version":"v1",""# + key + #"":\#(lines)}"#
    return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

let coachMayDoLinesTests: [Test] = [
    Test("The lines are read from KIFF's category_lines only: a top-level lines, which KIFF no longer serves, is not read") {
        let line = #"[{"group":"goes_ahead","category":"read","words":"Read product pages"}]"#
        try expectEqual(try draft(line).mayDo?.lines.map(\.words), ["Read product pages"])
        try expect(try draft(line, key: "lines").mayDo == nil, "only lines: no lines, the Cards' are drawn")
    },
    Test("A draft's lines are read in the approval's order") {
        let d = try draft(#"""
        [{"group":"cant","category":"money","words":"Pay or place an order"},
         {"group":"goes_ahead","category":"read","words":"Read product pages"},
         {"group":"goes_ahead","category":"search","words":"Search a shop's box"},
         {"group":"hands_to_you","category":"identity","words":"Signing in to a shop"}]
        """#)
        guard let groups = d.mayDo?.groups else { throw Failure(description: "no lines read") }
        try expectEqual(groups.map(\.0), [.goesAhead, .handsToYou, .cant])
        try expectEqual(groups[0].1.map(\.words), ["Read product pages", "Search a shop's box"])
        try expectEqual(groups[0].1.map(\.category), ["read", "search"])
    },
    Test("One line that doesn't read and none are kept: the Cards' lines are drawn, and the draft still reads") {
        let good = #"{"group":"goes_ahead","category":"read","words":"Read product pages"}"#
        for bad in [#"{"group":"later","category":"read","words":"x"}"#, #"{"group":"asks_first","category":"","words":"y"}"#,
                    #"{"group":"asks_first","category":"unclear"}"#, "42",
                    #"{"group":"goes_ahead","category":"read","words":"\u200b"}"#, #"{"group":"goes_ahead","category":"\u2060","words":"x"}"#] {
            let d = try draft("[\(good),\(bad)]")
            try expect(d.mayDo?.isEmpty == true, bad)
            try expectEqual(d.id, "d1")
        }
        try expectEqual(try draft("[\(good)]").mayDo?.lines.count, 1)
    },
    Test("A draft with no lines, or lines of another shape, is drawn from its Cards") {
        let none = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"d1","agent_id":"a1","status":"draft","version":"v1"}"#.utf8))
        try expect(none.mayDo == nil)
        try expect(try draft(#""not a list""#).mayDo?.isEmpty == true)
        try expect(try draft("[]").mayDo?.isEmpty == true)
    },
    Test("Each category's name is the shared words' by KIFF's id, with no mapping, and an unknown id has none") {
        for id in ["read", "search", "change", "send", "identity", "data_out", "money", "closed", "unclear"] {
            try expectEqual(AccountClient.Draft.MayDoLines.categoryKey(id), "card.category.\(id)")
        }
        try expect(AccountClient.Draft.MayDoLines.categoryKey("teleport") == nil)
        try expectEqual(AccountClient.Draft.MayDoLines.Group.allCases.map(AccountClient.Draft.MayDoLines.titleKey),
                        ["may_do.goes_ahead", "may_do.asks_first", "may_do.hands_to_you", "may_do.cant"])
    },
    Test("Coach's approval card draws the lines when the draft carries them, else the Cards' lines as before") {
        let src = try String(contentsOfFile: "Sources/App/coach/SetupApprovalCard.swift", encoding: .utf8)
        // Only what's signed: with picks, the preview's lines alone, never the un-picked draft's.
        try expect(src.contains("if let mayDo = shown.mayDo, !mayDo.isEmpty {"))
        try expect(!src.contains("shown.mayDo ?? draft.mayDo"), "no fallback to the draft")
        try expect(src.contains("MayDoLinesView(lines: mayDo)"))
        let view = try String(contentsOfFile: "Sources/App/coach/MayDoLinesView.swift", encoding: .utf8)
        try expect(view.contains(#"words.line("may_do.one_approval")"#), "the one-approval line, right above Approve")
    },
    Test("one card, one language: KIFF's heading and its word for what each line's calls do, where it sends them; none where it leaves one out; the app's own from a KIFF that sends neither") {
        let spoke = try draft(#"[{"group":"goes_ahead","category":"read","words":"Reads your inbox","group_words":"Fait tout seul","category_words":"Lire"},{"group":"goes_ahead","category":"send","words":"Adds an event with no guest","group_words":"Fait tout seul"}]"#)
        guard let lines = spoke.mayDo else { throw Failure(description: "lines read") }
        try expectEqual(lines.heading(.goesAhead).words, "Fait tout seul")
        try expectEqual(lines.kindKey(lines.lines[0]).words, "Lire")
        try expect(lines.kindKey(lines.lines[1]).words == nil && lines.kindKey(lines.lines[1]).key == nil,
                   "KIFF speaks and left this one out on purpose: no small line, never the app's \"Send\"")
        guard let old = try draft(#"[{"group":"goes_ahead","category":"send","words":"Sends the reply"}]"#).mayDo else { throw Failure(description: "old lines read") }
        try expect(!old.kiffWords && old.heading(.goesAhead).words == nil, "a KIFF that sends neither: the app's own heading")
        try expectEqual(old.kindKey(old.lines[0]).key, "card.category.send")
        guard let blank = try draft(#"[{"group":"cant","category":"money","words":"Pays","group_words":"  ","category_words":""}]"#).mayDo else { throw Failure(description: "blank lines read") }
        try expect(!blank.kiffWords, "words that say nothing are none said")
    },
    // The owner's shorter card (design/card-before-the-yes): a line KIFF folds goes under Details on the same card, word for word;
    // were every line folded, none is. A fold of another shape keeps the line on top, and never drops it.
    Test("what KIFF folds goes under Details, word for word, and nothing signed is left out") {
        guard let d = try draft(#"""
        [{"group":"asks_first","category":"limit","words":"refund: up to €320 each; more asks you first"},
         {"group":"asks_first","category":"limit","words":"KIFF's own stop: 10,000 calls a day","folded":true},
         {"group":"cant","category":"closed","words":"It can't send anything.","folded":"yes"}]
        """#).mayDo else { throw Failure(description: "no lines read") }
        try expectEqual(d.lines.count, 3)
        try expectEqual(d.topGroups.flatMap(\.1).map(\.words), ["refund: up to €320 each; more asks you first", "It can't send anything."])
        try expectEqual(d.foldedWords, ["KIFF's own stop: 10,000 calls a day"])
        guard let all = try draft(#"[{"group":"cant","category":"closed","words":"x","folded":true}]"#).mayDo else { throw Failure(description: "folded line read") }
        try expectEqual(all.topGroups.flatMap(\.1).map(\.words), ["x"])
        try expect(all.foldedWords.isEmpty, "every line folded: none is, and all stand on top")
    },
    Test("a line that buys is drawn term by term, how it buys under Details, and only where its terms are the line") {
        let line = "Up to €30 a purchase · Pays with the saved card · Fills in your address"
        let terms = #"[{"kind":"figure","words":"Up to €30 a purchase"},{"kind":"pay_with","words":"Pays with the saved card"},{"kind":"fills_in","words":"Fills in your address","folded":true}]"#
        guard let d = try draft(#"[{"group":"goes_ahead","category":"money","words":"\#(line)","terms":\#(terms)}]"#).mayDo else { throw Failure(description: "no lines read") }
        try expectEqual(d.topGroups.flatMap(\.1).map(\.words), ["Up to €30 a purchase", "Pays with the saved card"])
        try expectEqual(d.foldedWords, ["Fills in your address"])
        try expectEqual(d.topGroups.flatMap(\.1).map(\.category), ["money", "money"])
        // A figure marked folded stays on top: only how it buys may fold.
        let figureFolded = #"[{"kind":"figure","words":"Up to €30 a purchase","folded":true},{"kind":"pay_with","words":"Pays with the saved card"},{"kind":"fills_in","words":"Fills in your address"}]"#
        guard let f = try draft(#"[{"group":"goes_ahead","category":"money","words":"\#(line)","terms":\#(figureFolded)}]"#).mayDo else { throw Failure(description: "figure line read") }
        try expectEqual(f.topGroups.flatMap(\.1).count, 3)
        try expect(f.foldedWords.isEmpty, "a sum never folds away")
        // Terms that aren't exactly the line are no terms: the line is drawn whole.
        let other = #"[{"kind":"figure","words":"Up to €300 a purchase"},{"kind":"fills_in","words":"Fills in your address","folded":true}]"#
        guard let o = try draft(#"[{"group":"goes_ahead","category":"money","words":"\#(line)","terms":\#(other)}]"#).mayDo else { throw Failure(description: "other line read") }
        try expectEqual(o.topGroups.flatMap(\.1).map(\.words), [line])
        try expect(o.foldedWords.isEmpty, "drawn whole, nothing folded")
    },
    Test("the approval card and the Card tab draw only what's on top, and what's folded under a Details of their own") {
        let card = try String(contentsOfFile: "Sources/App/coach/MayDoLinesView.swift", encoding: .utf8)
        try expect(card.contains("ForEach(lines.topGroups, id: \\.0)") && card.contains("ForEach(Array(lines.foldedWords.enumerated())"), "the approval card")
        let band = try String(contentsOfFile: "Sources/App/taf/CardBandView.swift", encoding: .utf8)
        try expect(band.contains("band.topGroups.first { $0.0 == g }") && band.contains("let folded = band.foldedWords"), "the Card tab")
        try expect(band.contains("{ bandPanel; goesAhead; foot; details }") && band.contains("{ goesAhead; foot; details }"), "both widths")
    },
]
