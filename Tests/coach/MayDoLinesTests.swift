import Foundation

/// A draft's lines as KIFF serves them (`lines`, design/card-lines.md, cloud#733), read leniently and grouped in the
/// approval's order (design/card-lines-apple-mockup), as the iPhone's CardLinesTests.
private func draft(_ lines: String) throws -> AccountClient.Draft {
    let json = #"{"id":"d1","agent_id":"a1","status":"draft","version":"v1","lines":\#(lines)}"#
    return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

let coachMayDoLinesTests: [Test] = [
    Test("A draft's lines are read in the approval's order, and a broken line is left out, never the draft") {
        let d = try draft(#"""
        [{"group":"cant","category":"money","words":"Pay or place an order"},
         {"group":"goes_ahead","category":"read","words":"Read product pages"},
         {"group":"goes_ahead","category":"search","words":"Search a shop's box"},
         {"group":"hands_to_you","category":"identity","words":"Signing in to a shop"},
         {"group":"later","category":"read","words":"x"},
         {"group":"asks_first","category":"","words":"y"},
         {"group":"asks_first","category":"unclear"},
         42]
        """#)
        guard let groups = d.mayDo?.groups else { throw Failure(description: "no lines read") }
        try expectEqual(groups.map(\.0), [.goesAhead, .handsToYou, .cant])
        try expectEqual(groups[0].1.map(\.words), ["Read product pages", "Search a shop's box"])
        try expectEqual(groups[0].1.map(\.category), ["read", "search"])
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
        try expect(src.contains("if let mayDo = shown.mayDo ?? draft.mayDo, !mayDo.isEmpty {"))
        try expect(src.contains("MayDoLinesView(lines: mayDo)"))
        let view = try String(contentsOfFile: "Sources/App/coach/MayDoLinesView.swift", encoding: .utf8)
        try expect(view.contains(#"words.line("may_do.one_approval")"#), "the one-approval line, right above Approve")
    },
]
