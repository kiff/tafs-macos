import Foundation

// A taf's item as a card that leads with what it holds (design/typed-items-mockup, frames 2 and 3): the layout follows
// the fields an item fills, never its kind. Built from tafs cloud's fixtures (contracts/items-fixtures.json), each test
// plants a card with a field missing or marked, and checks what the card and the opened item draw.

/// The trip scenario as tafs cloud served it: a headline, three facts and three steps.
private func trip() throws -> [String: Any] {
    let f = try (JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/items-fixtures.json"))) as? [String: Any])
        .unwrap("items-fixtures.json reads as an object")
    let scenarios = try (f["scenarios"] as? [[String: Any]]).unwrap("its scenarios")
    return try (scenarios.first { $0["name"] as? String == "trip" }?["served"] as? [String: Any]).unwrap("the trip scenario")
}

private func card(_ served: [String: Any]) throws -> TafItemCard {
    TafItemCard(try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served)))
}

/// Six facts, the first four marked `card` when `marked`, as tafs cloud marks them.
private func sixFacts(marked: Bool) throws -> [String: Any] {
    var served = try trip()
    let one = try ((served["facts"] as? [[String: Any]])?.first).unwrap("a fact")
    served["facts"] = (0..<6).map { n -> [String: Any] in
        var fact = one
        fact["display"] = "value \(n)"
        // The served fixture marks its own facts (tafs#3189): start each copy unmarked, then mark as this test means.
        fact.removeValue(forKey: "card")
        if marked && n < 4 { fact["card"] = true }
        return fact
    }
    return served
}

private func view(_ name: String) throws -> String {
    let views = try String(contentsOfFile: "Sources/App/taf/TafItemViews.swift", encoding: .utf8)
    guard let start = views.range(of: name) else { throw Failure(description: "\(name) in TafItemViews.swift") }
    let rest = views[start.upperBound...]
    // Up to the next member at the struct's own indentation.
    return String(rest[..<(rest.range(of: "\n    private var ")?.lowerBound ?? rest.range(of: "\n    /// ")?.lowerBound ?? rest.endIndex)])
}

let tafTypedItemCardsTests: [Test] = [
    Test("the card shows the facts tafs cloud marks, and the opened item shows them all") {
        let marked = try card(try sixFacts(marked: true))
        try expectEqual(marked.cardFacts.map(\.display), ["value 0", "value 1", "value 2", "value 3"])
        try expectEqual(marked.facts.count, 6)
    },

    Test("until tafs cloud marks facts, a card shows every fact: the app never cuts on its own") {
        try expectEqual(try card(try sixFacts(marked: false)).cardFacts.count, 6)
    },

    Test("the step under way is the one tafs cloud marks, never one the app picks") {
        var served = try trip()
        try expect(try card(served).currentStep == nil, "no mark, no step under way")
        try expectEqual((try card(served)).barLine(served: { $0 }), served["steps_line"] as? String)
        var steps = try (served["steps"] as? [[String: Any]]).unwrap("steps")
        steps[1]["current"] = true
        served["steps"] = steps
        let marked = try card(served)
        try expectEqual(marked.currentStep?.text, steps[1]["text"] as? String)
        try expectEqual(marked.barLine(served: { $0 }),
                        [served["steps_line"] as? String, steps[1]["text"] as? String].compactMap { $0 }.joined(separator: " · "))
    },

    Test("an item waiting on the person is outlined, and an unknown tone never is") {
        var served = try trip()
        try expect(!(try card(served)).waiting, "done isn't waiting")
        var state = try (served["state"] as? [String: Any]).unwrap("state")
        state["tone"] = "waiting_on_you"
        served["state"] = state
        try expect(try card(served).waiting, "waiting_on_you outlines")
        state["tone"] = "something_newer"
        served["state"] = state
        try expect(!(try card(served)).waiting, "an unknown tone is neutral")
    },

    Test("each part taken away leaves the rest of the card; an item with only a title and a state is today's card") {
        let full = try trip()
        let parts = ["headline", "facts", "steps", "steps_line", "preview", "links"]
        for key in parts {
            var served = full
            served.removeValue(forKey: key)
            let c = try card(served)
            switch key {
            case "headline": try expect(c.headline == nil, key)
            case "facts": try expect(c.cardFacts.isEmpty, key)
            case "steps": try expect(c.steps.isEmpty && c.currentStep == nil, key)
            case "steps_line": try expect(c.stepsLine == nil, key)
            case "preview": try expect(c.preview == nil, key)
            default: try expect(c.links.isEmpty, key)
            }
            try expect(!c.title.text.isEmpty, "\(key): the title stays")
        }
        var bare = full
        parts.forEach { bare.removeValue(forKey: $0) }
        let c = try card(bare)
        try expect(c.headline == nil && c.cardFacts.isEmpty && c.steps.isEmpty && c.preview == nil && c.links.isEmpty, "today's card")
        try expect(c.barLine(served: { $0 }) == nil, "no bar line")
    },

    Test("the card draws the marked facts and folds the steps, with no links; the opened item draws all of it") {
        let cardView = try view("private var cardView: some View {")
        try expect(cardView.contains("factsView(card.cardFacts)"), "the card draws the marked facts")
        try expect(cardView.contains("stepsBar"), "the card folds the steps")
        try expect(!cardView.contains("card.links"), "the card has no links")
        try expect(cardView.contains("TafItemCardView(card: card, whole: true)"), "a click opens the whole item")
        try expect(cardView.contains("card.waiting"), "an item waiting on the person is outlined")
        let whole = try view("private var wholeItem: some View {")
        try expect(whole.contains("factsView(card.facts)"), "every fact")
        try expect(whole.contains("everyStep"), "every step")
        try expect(whole.contains("card.links"), "the links")
        try expect(!cardView.contains("actions") && !whole.contains("actions"), "no action button until tafs cloud serves one")
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
