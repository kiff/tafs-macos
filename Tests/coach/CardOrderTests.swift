import Foundation

/// Coach's line comes before the card it asks with (the iPad's `SetupThread.items`, kiff/tafs#58 and #423; Android,
/// Windows and Linux draw it the same): tafs cloud may serve a waiting card before the words Coach wrote with it, and the
/// owner saw the Mac draw "Sign in at the vendor" above "I'm waiting for you to sign in to Stripe", where the iPad
/// draws it below.
private func page(_ items: String) throws -> Thread.Page {
    try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[\#(items)]}"#.utf8))
}
private func order(_ p: Thread.Page) -> [String] {
    p.items.map { item -> String in
        switch item {
        case .message(let m, _): return "m:" + m.text
        case .card(let c, _): return "c:" + c.id
        default: return "?"
        }
    }
}
private func message(_ from: String, _ text: String, _ at: String, session: String? = "s1") -> String {
    let s = session.map { #","session":"\#($0)""# } ?? ""
    return #"{"type":"message","message":{"from":"\#(from)","text":"\#(text)","at":"\#(at)"\#(s)}}"#
}
private func card(_ id: String, _ at: String, waits: String? = "owner", answered: Bool = false) -> String {
    let w = waits.map { #","waits":"\#($0)""# } ?? ""
    let a = answered ? #","answer":{"words":"Done","state":"answered"}"# : ""
    return #"{"type":"card","card":{"key":"s1:\#(id)","session":"s1","at":"\#(at)"\#(a),"component":{"id":"\#(id)","type":"sign_in","title":"Sign in at the vendor"\#(w)}}}"#
}

let coachCardOrderTests: [Test] = [
    Test("A card that waits for the person comes after what Coach wrote with it, up to the person's next message") {
        // Served card first, Coach's line a moment later: drawn line, then card.
        let p = try page([message("owner", "Connect stripe", "2026-12-18T01:06:00Z"),
                          card("signin", "2026-12-18T01:06:10Z"),
                          message("taf", "I'm waiting for you to sign in to Stripe.", "2026-12-18T01:06:12Z")].joined(separator: ","))
        try expectEqual(order(p), ["m:Connect stripe", "m:I'm waiting for you to sign in to Stripe.", "c:signin"])
        // The person's next message closes it: Coach's words after that stay below the card.
        let later = try page([card("signin", "2026-12-18T01:06:10Z"),
                              message("taf", "Waiting.", "2026-12-18T01:06:12Z"),
                              message("owner", "ok", "2026-12-18T01:07:00Z"),
                              message("taf", "Thanks.", "2026-12-18T01:07:05Z")].joined(separator: ","))
        try expectEqual(order(later), ["m:Waiting.", "c:signin", "m:ok", "m:Thanks."])
        // Waiting cards with the same line keep their own order after it, one that waits on a service too (as the iPad and Android).
        let two = try page([card("approve", "2026-12-18T01:06:08Z"),
                            card("signin", "2026-12-18T01:06:10Z"),
                            card("result", "2026-12-18T01:06:11Z", waits: "service"),
                            message("taf", "Two things for you.", "2026-12-18T01:06:12Z")].joined(separator: ","))
        try expectEqual(order(two), ["m:Two things for you.", "c:approve", "c:signin", "c:result"])
        // Only Coach's lines of the card's own session move it, as on the iPad: another session's line, or one with no
        // session, leaves the card at its own time.
        for other in [message("taf", "Elsewhere.", "2026-12-18T01:06:12Z", session: "s2"), message("taf", "Elsewhere.", "2026-12-18T01:06:12Z", session: nil)] {
            let p = try page([card("signin", "2026-12-18T01:06:10Z"), other].joined(separator: ","))
            try expectEqual(order(p), ["c:signin", "m:Elsewhere."])
        }
    },
    Test("An answered card, one that waits for no one, and a thread with no times keep tafs cloud's order") {
        let answered = try page([card("signin", "2026-12-18T01:06:10Z", answered: true),
                                 message("taf", "Signed in.", "2026-12-18T01:06:12Z")].joined(separator: ","))
        try expectEqual(order(answered), ["c:signin", "m:Signed in."])
        let quiet = try page([card("note", "2026-12-18T01:06:10Z", waits: nil),
                              message("taf", "Reading Stripe's tools.", "2026-12-18T01:06:12Z")].joined(separator: ","))
        try expectEqual(order(quiet), ["c:note", "m:Reading Stripe's tools."])
        let tie = try page([card("note", "2026-12-18T01:06:10Z", waits: nil),
                            message("taf", "Same time.", "2026-12-18T01:06:10Z")].joined(separator: ","))
        // A card that waits for no one keeps tafs cloud's order.
        try expectEqual(order(tie), ["c:note", "m:Same time."])
        // No times at all (a thread tafs cloud wrote before them): it keeps its order, a message never jumps a card.
        let untimed = try page(#"{"type":"card","card":{"key":"s1:signin","session":"s1","component":{"id":"signin","type":"sign_in","title":"Sign in","waits":"owner"}}},{"type":"message","message":{"from":"owner","text":"Done","session":"s1"}}"#)
        try expectEqual(order(untimed), ["c:signin", "m:Done"])
    },
]
