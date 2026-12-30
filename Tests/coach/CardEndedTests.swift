import Foundation

/// tafs cloud's three cards whose request ended (`.shared/contracts/conversation-ended.json`, written by its tests), each put on a
/// thread page as tafs cloud's conversation carries a card.
private func endedCards() throws -> [Thread.Card] {
    let fixture = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/conversation-ended.json"))
    guard let root = try JSONSerialization.jsonObject(with: fixture) as? [String: Any], let answer = root["answer"] as? [String: Any],
          let components = answer["components"] as? [[String: Any]], components.count == 3 else {
        throw Failure(description: "conversation-ended.json has no three components")
    }
    let items: [[String: Any]] = components.map { c in
        ["type": "card", "card": ["key": c["key"] ?? "", "session": c["session"] ?? "", "component": c["component"] ?? [:]]]
    }
    let page = try JSONSerialization.data(withJSONObject: ["working": false, "items": items])
    return try JSONDecoder().decode(Thread.Page.self, from: page).items.compactMap { if case .card(let card, _) = $0 { return card } else { return nil } }
}

let coachCardEndedTests: [Test] = [
    Test("a card whose request tafs cloud ended says so in its words, with Ask again where it can be asked anew, and waits on nobody") {
        let cards = try endedCards()
        try expectEqual(cards.count, 3)
        let words = "This request is no longer open, so there's nothing to approve here. If you still want it, tell Coach."
        try expectEqual(cards[0].ended?.words, words)
        try expectEqual(cards[0].ended?.again?.button, "Ask again")
        try expectEqual(cards[0].ended?.again?.ask, "I still want to connect Stripe.")
        try expectEqual(cards[1].ended?.again?.ask, "I still want to connect Gmail.")
        try expect(cards[2].ended != nil && cards[2].ended?.again == nil, "one its person turned down: its words, and no Ask again")
        try expect(cards.allSatisfy { !$0.waitsForPerson }, "an ended request waits on nobody, though it says waits: owner")
    },
    Test("an ended mark with no words, or words that show nothing, is no end; a button with no message is no Ask again") {
        func card(_ ended: String) throws -> Thread.Card? {
            let json = #"{"working":false,"items":[{"type":"card","card":{"key":"s#a","session":"s","component":{"id":"a","type":"sign_in","waits":"owner","ended":"# + ended + "}}}]}"
            return try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).items.compactMap { if case .card(let c, _) = $0 { return c } else { return nil } }.first
        }
        try expect(try card(#"{"words":"  "}"#)?.ended == nil, "blank words")
        try expect(try card(#"{"at":"2026-12-28T13:05:00Z"}"#)?.ended == nil, "no words")
        try expect(try card(#""over""#)?.ended == nil, "of another shape")
        try expect(try card(#"{"words":"Over.","again":{"words":{"button":"Ask again"}}}"#)?.ended?.again == nil, "no message to send")
        try expect(try card(#"{"words":"Over.","again":{"ask":"Again.","words":{"button":""}}}"#)?.ended?.again == nil, "no button")
        try expect(try card(#"{"words":"Over."}"#)?.waitsForPerson == false, "an end waits on nobody")
    },
    Test("Coach draws an ended request by its words and Ask again, which sends its message, before any card that answers it") {
        let view = try String(contentsOfFile: "Sources/App/coach/CoachView.swift", encoding: .utf8)
        try expect(view.contains(#"} else if let ended = card.ended, card.type == "sign_in" || card.grants || card.type == "approval" {"#),
                   "drawn before the sign-in and approval cards")
        try expect(view.contains("EndedRequestCard(title: card.title, ended: ended) { ask in Task { await model.sendAgain(ask) } }"))
        try expect(view.contains("Button(again.button) { askAgain(again.ask) }"))
        let endedAt = view.range(of: "} else if let ended = card.ended")!.lowerBound
        let signInAt = view.range(of: "        } else if card.type == \"sign_in\" {\n            signIn(card)")!.lowerBound
        try expect(endedAt < signInAt, "before the sign-in card's own branch")
    },
]
