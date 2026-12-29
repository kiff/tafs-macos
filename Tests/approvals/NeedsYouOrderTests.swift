import Foundation

/// Needs you's one order (`needs_you_order` on Home, tafs docs/api.md), as Windows' `NeedsYouOrderTests` and Android's
/// `NeedsYouOrderTest`: read each part on its own, and the page's cards put in it, nothing dropped and nothing twice.
private func ref(_ list: String, _ id: String) -> NeedsYouRef { NeedsYouRef(list: list, id: id) }

let approvalsNeedsYouOrderTests: [Test] = [
    Test("Home reads its one order, each part once, one that doesn't read left out alone; none sent is none, so the page keeps its own") {
        let page = try JSONDecoder().decode(Home.Page.self, from: Data(#"""
        {"tafs":[],"needs_you_order":[{"list":"sign_ins","id":"s1"},{"list":"kiff_held","id":"h1"},{"list":"sign_ins","id":"s1"},
         {"list":"","id":"x"},{"list":"doors"},42,{"list":"refusals","id":" r1 "}]}
        """#.utf8))
        try expectEqual(page.needsYouOrder, [ref("sign_ins", "s1"), ref("kiff_held", "h1"), ref("refusals", "r1")])
        let none = try JSONDecoder().decode(Home.Page.self, from: Data(#"{"tafs":[]}"#.utf8))
        try expect(none.needsYouOrder == nil, "no order: the page's own")
        let shape = try JSONDecoder().decode(Home.Page.self, from: Data(#"{"tafs":[],"needs_you_order":{"list":"x"}}"#.utf8))
        try expect(shape.needsYouOrder == nil, "of another shape: the page's own")
    },
    Test("the cards in Home's order: KIFF's newest it doesn't name first, then each in its place, a card of several parts at its first, then the rest as the page had them") {
        let drawn: [(refs: [NeedsYouRef], newest: Bool, item: String)] = [
            ([ref("your_steps", "a")], false, "step"),
            ([ref("sign_ins", "b")], false, "sign-in"),
            ([], true, "did this happen"),
            ([ref("kiff_held", "new")], true, "held, not named yet"),
            ([ref("kiff_held", "h")], true, "held"),
            ([ref("doors", "r2"), ref("doors", "r1")], false, "door row"),
            ([], false, "knock-free row"),
        ]
        let order = [ref("doors", "r1"), ref("kiff_held", "h"), ref("sign_ins", "b"), ref("your_steps", "a"), ref("doors", "r2")]
        try expectEqual(NeedsYouOrder.arrange(order, drawn),
                        ["did this happen", "held, not named yet", "door row", "held", "sign-in", "step", "knock-free row"])
        try expectEqual(NeedsYouOrder.arrange(nil, drawn), drawn.map(\.item))
        try expectEqual(NeedsYouOrder.arrange([], drawn).count, drawn.count)
    },
    Test("a sign-in goes by Home's own id where it sends one, and a held send by its own list") {
        let page = try JSONDecoder().decode(Home.Page.self, from: Data(#"""
        {"tafs":[],"sign_ins":[{"id":"sign_in_stopped:t1:g1:shop.example","kind":"sign_in_stopped","grant":"g1","site":"shop.example","taf":{"id":"t1","name":"T"},
          "words":{"title":"t","line":"l","sign_in":"Sign in again","skip":"Skip"}},
         {"kind":"sign_in_soon","grant":"g2","site":"portal.example","taf":{"id":"t2","name":"U"},"words":{"title":"t","line":"l","sign_in":"Sign in again","later":"Later"}}],
         "your_turns":[{"grant":"g3","hand":"h3","words":{"title":"t","open":"o","not_now":"n"}}],
         "held_sends":[{"kind":"send","grant":"g4","hand":"h4","words":{"title":"t","line":"l","open":"o","not_now":"n"}}]}
        """#.utf8))
        try expectEqual(page.signIns.map(\.orderID), ["sign_in_stopped:t1:g1:shop.example", "sign_in_soon|g2|portal.example|t2"])
        try expectEqual(page.yourTurns.map(\.list), ["your_turns", "held_sends"])
    },
]
