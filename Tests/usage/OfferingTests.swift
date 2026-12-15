import Foundation

private let shared = URL(fileURLWithPath: ".shared")

/// An RFC 6901 pointer's tokens ("/items/1/buy" → ["items", "1", "buy"]), with ~1 and ~0 read back.
private func path(_ pointer: String) -> [String] {
    pointer.split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        .map { $0.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~") }
}

/// `doc` with the value at `path` set, or removed when `value` is nil. A pointer whose parent isn't there, or an index
/// past a list's end, fails the case, as kiff/tafs's reference walk does: a case never quietly tests something else.
private func setting(_ doc: Any, _ path: [String], to value: Any?) throws -> Any {
    guard let key = path.first else { return value ?? doc }
    let rest = Array(path.dropFirst())
    if var object = doc as? [String: Any] {
        if rest.isEmpty {
            object[key] = value
        } else {
            guard let next = object[key] else { throw Failure(description: "no \(key) under the pointer") }
            object[key] = try setting(next, rest, to: value)
        }
        return object
    }
    if var list = doc as? [Any], let i = Int(key), list.indices.contains(i) {
        if rest.isEmpty {
            if let value { list[i] = value } else { list.remove(at: i) }
        } else {
            list[i] = try setting(list[i], rest, to: value)
        }
        return list
    }
    throw Failure(description: "no \(key) under the pointer")
}

private func json(_ file: String) throws -> [String: Any] {
    guard let read = try JSONSerialization.jsonObject(with: Data(contentsOf: shared.appendingPathComponent(file))) as? [String: Any] else {
        throw Failure(description: "\(file) isn't an object")
    }
    return read
}

let usageOfferingTests: [Test] = [
    Test("kiff/tafs's buy vector, kiff.dev's cases: what each item draws and what a tap buys, every item compared") {
        guard let cases = try json("vectors/offering-buy.json")["cases"] as? [[String: Any]] else { throw Failure(description: "no cases") }
        var web = 0
        for c in cases {
            guard let name = c["name"] as? String, let file = c["contract"] as? String,
                  let expected = c["expect"] as? [String: Any], let wanted = expected["draw"] as? [String: String],
                  let tapWanted = expected["tap"] as? [String: Any], let tapped = c["tap"] as? String,
                  var answer: Any = try json(file)["answer"]
            else { throw Failure(description: "a case that doesn't read") }
            for (pointer, value) in (c["set"] as? [String: Any]) ?? [:] { answer = try setting(answer, path(pointer), to: value) }
            for pointer in (c["remove"] as? [String]) ?? [] { answer = try setting(answer, path(pointer), to: nil) }
            guard (answer as? [String: Any])?["channel"] as? String == "web" else { continue }
            web += 1
            let offering = try JSONDecoder().decode(Offering.self, from: JSONSerialization.data(withJSONObject: answer))
            for id in wanted.keys {
                try expect(offering.items.contains { $0.id == id }, "\(name): \(id) listed")
            }
            for item in offering.items {
                try expect(offering.draw(item).rawValue == (wanted[item.id] ?? "none"), "\(name): \(item.id) draws \(offering.draw(item).rawValue)")
            }
            let owns = (c["store"] as? [String: Any])?["owns"] as? String
            let got = offering.items.first { $0.id == tapped }.map { offering.tap($0, owns: owns) } ?? .nothing("not_drawn")
            let want: Offering.Tap
            switch tapWanted["do"] as? String {
            case "purchase": want = .purchase(tapWanted["product"] as? String ?? "")
            case "replace": want = .replace(from: tapWanted["from"] as? String ?? "", to: tapWanted["to"] as? String ?? "")
            default: want = .nothing(tapWanted["why"] as? String ?? "")
            }
            try expect(got == want, "\(name): tap \(got), want \(want)")
        }
        // Every kiff.dev case the vector holds, and at least the 7 it held when this was written.
        try expect(web >= 7, "kiff.dev's cases: \(web)")
    },
    Test("kiff.dev's offering reads leniently: an item that doesn't read is left out, a flag is only KIFF's true, KIFF's words are shown only") {
        let o = try JSONDecoder().decode(Offering.self, from: Data(#"""
        {"channel":"web","store":"web","billed_by":"google","items":[
          {"id":"solo","kind":"plan","name":"Solo","line":"500 credits a month","credits":500,"buy":"yes","current":true,"product":"kiff_solo_monthly"},
          {"id":"gift","kind":"gift","name":"Gift","line":"x","credits":5},
          {"id":"Bad Id","kind":"pack","name":"Bad","line":"x","credits":5},
          {"id":"solo","kind":"plan","name":"Solo again","line":"x","credits":5}
        ],"words":{"billed_elsewhere":"Your plan is billed by Google Play."}}
        """#.utf8))
        try expectEqual(o.items.map(\.id), ["solo"])
        try expectEqual(o.items.first?.buy, false)
        try expectEqual(o.billedByAnother, true)
        try expectEqual(o.billedElsewhere, "Your plan is billed by Google Play.")
        // kiff.dev's own biller is Stripe: a plan it bills isn't billed elsewhere.
        try expectEqual(try JSONDecoder().decode(Offering.self, from: Data(#"{"channel":"web","billed_by":"stripe","items":[]}"#.utf8)).billedByAnother, false)
    },
    Test("kiff/tafs's plan-cards vector, kiff.dev's cases: each card's slot, price, heading and lines, every plan compared") {
        let buy = try json("vectors/offering-buy.json")["cases"] as? [[String: Any]] ?? []
        guard let cases = try json("vectors/plan-cards.json")["cases"] as? [[String: Any]] else { throw Failure(description: "no cases") }
        var web = 0
        for c in cases {
            guard let name = c["name"] as? String, let from = c["from"] as? String, let expected = c["expect"] as? [String: Any],
                  let base = buy.first(where: { $0["name"] as? String == from }), let file = base["contract"] as? String,
                  var answer: Any = try json(file)["answer"]
            else { throw Failure(description: "a case that doesn't read") }
            // The buy case's pointers first, then this case's: set, then remove.
            for step in [base, c] {
                for (pointer, value) in (step["set"] as? [String: Any]) ?? [:] { answer = try setting(answer, path(pointer), to: value) }
                for pointer in (step["remove"] as? [String]) ?? [] { answer = try setting(answer, path(pointer), to: nil) }
            }
            guard (answer as? [String: Any])?["channel"] as? String == "web" else { continue }
            web += 1
            let offering = try JSONDecoder().decode(Offering.self, from: JSONSerialization.data(withJSONObject: answer))
            let wanted = expected["cards"] as? [[String: Any]] ?? []
            let plans = offering.plans
            try expect(plans.map(\.id) == wanted.compactMap { $0["id"] as? String }, "\(name): the cards")
            for (i, plan) in plans.enumerated() {
                let want = wanted[i]
                let listed = Offering.lines(plan, after: i > 0 ? plans[i - 1] : nil)
                try expect(offering.webSlot(plan).rawValue == want["slot"] as? String, "\(name): \(plan.id)'s slot is \(offering.webSlot(plan).rawValue)")
                try expect(offering.webPrice(plan) == want["price"] as? String, "\(name): \(plan.id)'s price")
                try expect(listed.everythingIn?.id == want["everything_in"] as? String, "\(name): \(plan.id)'s heading")
                try expect(listed.lines == want["lines"] as? [String] ?? [], "\(name): \(plan.id)'s lines")
            }
            if let none = expected["none"] as? Bool {
                try expect((plans.isEmpty && offering.noneWords != nil) == none, "\(name): KIFF's line in the plans' place")
            }
        }
        // Every kiff.dev case the vector holds, and at least the 15 it held when this was written.
        try expect(web >= 15, "kiff.dev's cases: \(web)")
    },
    Test("a plan the store has scheduled for the renewal draws KIFF's line in the button's place, ahead of billed elsewhere") {
        // KIFF marks it on kiff.dev's channel too: the account's own record of the renewal, not the channel's (cloud#541).
        func offering(_ plus: String, billedBy: String = "google") throws -> Offering {
            try JSONDecoder().decode(Offering.self, from: Data(("""
            {"channel":"web","billed_by":"\(billedBy)","words":{"per_month":"a month","billed_elsewhere":"Billed by Google Play"},
             "items":[{"id":"solo_max","kind":"plan","name":"Solo Max","line":"5000 credits","credits":5000,"current":true,"scheduled":true,"scheduled_line":"Not this one"},
                      {"id":"solo_plus","kind":"plan","name":"Solo Plus","line":"1500 credits","credits":1500,\(plus)}]}
            """).utf8))
        }
        let line = "You'll move to Solo Plus at your next renewal, on 9 January 2027."
        let marked = try offering(#""scheduled":true,"scheduled_line":"\#(line)""#)
        try expectEqual(marked.webSlot(marked.plans[1]), .scheduled)
        try expectEqual(marked.plans[1].scheduledLine, line)
        // The current plan stays Current, whatever it's marked.
        try expectEqual(marked.webSlot(marked.plans[0]), .current)
        // A mark with no line, a blank one, or one of only direction marks is drawn as any card: billed elsewhere here.
        for plus in [#""scheduled":true"#, #""scheduled":true,"scheduled_line":"  ""#, #""scheduled":true,"scheduled_line":"\u200f\u200e""#] {
            let card = try offering(plus)
            try expect(card.webSlot(card.plans[1]) == .billedElsewhere, plus)
        }
        // A line without the mark is no scheduled card, and a mark that isn't KIFF's own JSON `true` is no mark.
        for mark in [#""scheduled_line":"\#(line)""#, #""scheduled":"true","scheduled_line":"\#(line)""#,
                     #""scheduled":1,"scheduled_line":"\#(line)""#, #""scheduled":false,"scheduled_line":"\#(line)""#] {
            let unmarked = try offering(mark)
            try expect(unmarked.webSlot(unmarked.plans[1]) == .billedElsewhere, mark)
        }
        // A plan a click would buy keeps Get, as Android's cardSlot: no plan billed yet and no current plan, so KIFF's buy
        // stands (`draw` is `.choose`), and the mark and its line change nothing.
        let buyable = try JSONDecoder().decode(Offering.self, from: Data(#"""
        {"channel":"web","words":{"per_month":"a month"},
         "items":[{"id":"solo_plus","kind":"plan","name":"Solo Plus","line":"1500 credits","credits":1500,"buy":true,"product":"solo_plus",
                   "price":{"text":"€19"},"scheduled":true,"scheduled_line":"\#(line)"}]}
        """#.utf8))
        try expectEqual(buyable.draw(buyable.plans[0]), .choose)
        try expectEqual(buyable.webSlot(buyable.plans[0]), .choose)
    },
    Test("the offering is KIFF's GET /v1/offering?channel=web", awaiting: {
        let transport = CannedTransport([(200, #"{"channel":"web","items":[]}"#)])
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        _ = try await AccountClient(transport: transport, session: session).offering()
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["GET /v1/offering?channel=web"])
    }),
]
