import Foundation

/// Needs you on the Mac draws every card that waits in one list, in Home's one order, as Windows and Android do.
let approvalsNeedsYouOrderMacTests: [Test] = [
    Test("every card that waits stands in one list, put in Home's order, each by the list and id tafs cloud names it by") {
        let src = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(src.contains("ForEach(parts) { part($0) }"), "one list")
        try expect(src.contains("return NeedsYouOrder.arrange(model.order, drawn.map { (refs: $0.refs, newest: $0.newest, item: $0) })"), "in Home's order")
        try expect(src.contains("order = page.needsYouOrder"), "the model keeps Home's order")
        for pin in [#"NeedsYouRef(list: "your_steps", id: s.handoff)"#, #"NeedsYouRef(list: "coach_waiting", id: c.id)"#,
                    #"NeedsYouRef(list: "replies_waiting", id: r.id)"#, "NeedsYouRef(list: t.list, id: t.hand)",
                    #"NeedsYouRef(list: "sign_ins", id: n.orderID)"#, #"NeedsYouRef(list: "reconnects", id: r.id)"#,
                    "NeedsYouRef(list: NeedsYouOrder.kiffHeld, id: h.id)", #"NeedsYouRef(list: "card_unit_exceptions", id: h.id)"#,
                    #"NeedsYouRef(list: "doors", id: $0)"#] {
            try expect(src.contains(pin), pin)
        }
        try expect(!src.contains("ForEach(calls) { card($0) }") && !src.contains("ForEach(knocked) { knockRow($0) }"), "no card drawn a second time outside the list")
    },
]
