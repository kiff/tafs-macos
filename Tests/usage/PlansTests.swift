import Foundation

/// Solo Plus and Solo Max on the Mac, as KIFF's contract pins them (kiff/tafs `contracts/kiff-usage-plans.json`, copied
/// from kiff/cloud's `TestUsagePlansContract`): the plans are shown in KIFF's words, the current one as KIFF marks it,
/// and nothing is bought here. Solo's product stays beside them, so the store still reads.
private func plansStore() throws -> Data {
    let file = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/kiff-usage-plans.json"))) as? [String: Any]
    guard let answer = file?["answer"] else { throw Failure(description: "no answer in the plans contract") }
    return try JSONSerialization.data(withJSONObject: ["plan": "solo", "store": answer])
}

let usagePlansTests: [Test] = [
    Test("the plans read as KIFF's contract pins them: Solo, Solo Plus, Solo Max in order, Solo current, each in KIFF's words") {
        let usage = try AccountClient.decoder.decode(KIFFUsage.self, from: try plansStore())
        guard let store = usage.store else { throw Failure(description: "no store read") }
        try expectEqual(store.soloProduct, "bot.tafs.solo.monthly")
        try expectEqual(store.plans.map(\.id), ["solo", "plus", "max"])
        try expectEqual(store.plans.map(\.name), ["Solo", "Solo Plus", "Solo Max"])
        try expectEqual(store.plans.map(\.line), ["500 credits a month", "3,000 credits a month", "12,000 credits a month"])
        try expectEqual(store.plans.map(\.current), [true, false, false])
        try expectEqual(store.plansWords?.noRollover, "Unused monthly credits end with the month. Packs never expire.")
        try expect(store.plansWords?.billedElsewhere?.contains("Google Play") == true, "where a plan billed by Google Play is changed")
        try expectEqual(store.tiers.map(\.id), ["solo", "plus", "max"])
        try expectEqual(store.packs, [])
    },
    Test("while KIFF's tiers are off, or before it marks a current plan, the Mac shows no plans list; a store from before plans still reads") {
        let before = try AccountClient.decoder.decode(KIFFUsage.self, from: Data(#"{"store":{"solo_product":"bot.tafs.solo.monthly"}}"#.utf8))
        try expectEqual(before.store?.plans, [])
        try expectEqual(before.store?.tiers, [])
        let soloAlone = try AccountClient.decoder.decode(KIFFUsage.self, from: Data(#"{"store":{"solo_product":"s","plans":[{"id":"solo","name":"Solo","line":"500 credits a month","current":true}]}}"#.utf8))
        try expectEqual(soloAlone.store?.plans.count, 1)
        try expectEqual(soloAlone.store?.tiers, [])
        let unmarked = try AccountClient.decoder.decode(KIFFUsage.self, from: Data(#"{"store":{"solo_product":"s","plans":[{"id":"solo","name":"Solo","line":"a"},{"id":"plus","name":"Solo Plus","line":"b"}]}}"#.utf8))
        try expectEqual(unmarked.store?.tiers, [])
    },
    Test("a plan row that doesn't read is left out, never the store; a direction character is taken out of KIFF's words") {
        let usage = try AccountClient.decoder.decode(KIFFUsage.self, from: Data(#"{"store":{"solo_product":"s","plans":[{"id":"solo","name":"Solo","line":"500","current":true},{"id":"plus","line":"no name"},{"id":"max","name":"Solo‮ Max","line":"12,000","current":"yes"}],"plans_words":{"no_rollover":"‏ ","billed_elsewhere":7}}}"#.utf8))
        guard let store = usage.store else { throw Failure(description: "the store went with a bad row") }
        try expectEqual(store.plans.map(\.id), ["solo", "max"])
        try expectEqual(store.plans[1].name, "Solo Max")
        try expectEqual(store.plans[1].current, false)
        try expectEqual(store.plansWords?.noRollover, nil)
        try expectEqual(store.plansWords?.billedElsewhere, nil)
    },
]

private let tierSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

/// A store with Solo, Plus and Max listed, and the credit packs (the First month one too), for an account billed by
/// `source` on `plan`.
private func usage(source: String?, plan: String? = "solo", current: String = "solo") throws -> KIFFUsage {
    let billing = source.map { #","billing":{"source":"\#($0)"}"# } ?? ""
    let plans = ["solo", "plus", "max"].map { #"{"id":"\#($0)","name":"\#($0)","line":"l","current":\#($0 == current)}"# }.joined(separator: ",")
    let packs = [("credits-firstmonth", true), ("credits-500", false), ("credits-1500", false)]
        .map { #"{"id":"\#($0.0)","name":"N \#($0.0)","line":"l","apple_product":"a","once":\#($0.1)}"# }.joined(separator: ",")
    let planField = plan.map { #""plan":"\#($0)","# } ?? ""
    let json = #"{\#(planField)"store":{"solo_product":"s","plans":[\#(plans)],"packs":[\#(packs)]}\#(billing)}"#
    return try AccountClient.decoder.decode(KIFFUsage.self, from: Data(json.utf8))
}

private func balance(_ buy: String) throws -> Usage.Balance {
    try AccountClient.decoder.decode(Usage.Balance.self, from: Data(#"{"balance":{"state":"ok","words":"w","buy":\#(buy)}}"#.utf8))
}

let usageTierCheckoutTests: [Test] = [
    Test("Solo, the tiers and the credit packs are offered on kiff.dev only where KIFF's can_buy.web says, and nothing else") {
        let all = WebSale(solo: true, tiers: true, packs: ["credits-500", "credits-1500", "credits-firstmonth"])
        try expectEqual(try usage(source: nil, plan: nil, current: "none").soloOnWeb(all)?.id, "solo")
        try expectEqual(try usage(source: nil).soloOnWeb(all)?.id, nil)
        try expectEqual(try usage(source: nil, plan: nil, current: "none").soloOnWeb(WebSale())?.id, nil)
        // Exactly the packs KIFF names, in the store's order, never the First month pack even if named.
        try expectEqual(try usage(source: nil).packsOnWeb(all).map(\.id), ["credits-500", "credits-1500"])
        try expectEqual(try usage(source: nil).packsOnWeb(WebSale(packs: ["credits-1500"])).map(\.id), ["credits-1500"])
        try expectEqual(try usage(source: nil).packsOnWeb(WebSale()).count, 0)
        try expectEqual(try usage(source: nil).packsOnWeb(nil).count, 0)
        // The tiers on can_buy.web.tiers alone, less the one the account is on; Solo never among them.
        try expectEqual(try usage(source: nil).tiersOnWeb(all).map(\.id), ["plus", "max"])
        try expectEqual(try usage(source: nil, current: "plus").tiersOnWeb(all).map(\.id), ["max"])
        try expectEqual(try usage(source: nil).tiersOnWeb(WebSale(solo: true, packs: ["credits-500"])).count, 0)
        try expectEqual(try usage(source: nil).tiersOnWeb(nil).count, 0)
    },
    Test("what kiff.dev sells is read from KIFF's can_buy.web; an answer without it sells nothing on the web", awaiting: {
        let said = #"{"state":"ok","can_buy":{"solo":false,"packs":true,"web":{"solo":true,"tiers":false,"packs":["credits-500"]}}}"#
        let transport = CannedTransport([(200, said)])
        let sale = try await AccountClient(transport: transport, session: tierSession).webSale()
        try expectEqual(sale, WebSale(solo: true, tiers: false, packs: ["credits-500"]))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["GET /v1/me/usage/credits"])
        // The stores' flags alone (no web): nothing on the web.
        let older = try await AccountClient(transport: CannedTransport([(200, #"{"can_buy":{"solo":true,"packs":true,"tiers":true}}"#)]),
                                            session: tierSession).webSale()
        try expectEqual(older, WebSale())
    }),
    Test("a plan or a pack is sent as KIFF names it, and nothing outside the closed set or KIFF's id shape", awaiting: {
        for (item, sent) in [(WebCheckout.plan("solo"), #"{"plan":"solo"}"#), (.plan("plus"), #"{"plan":"solo_plus"}"#),
                             (.pack("credits-500"), #"{"pack":"credits-500"}"#)] {
            let transport = CannedTransport([(200, #"{"url":"https://checkout.stripe.com/c/pay/x"}"#)])
            _ = try await AccountClient(transport: transport, session: tierSession).webCheckout(item)
            try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), sent)
        }
        for item in [WebCheckout.plan("ultra"), .pack("Credits 500"), .pack("../x"), .pack("")] {
            let none = CannedTransport([])
            do {
                _ = try await AccountClient(transport: none, session: tierSession).webCheckout(item)
                throw Failure(description: "\(item) was sent")
            } catch is KIFFError {}
            try expectEqual(none.sent.count, 0)
        }
    }),
    Test("tafs cloud's balance still reads buy.tiers (KIFF's store flag), and the plans map to KIFF's checkout names") {
        let fixture = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/tafs-balance-buy-tiers.json"))) as? [String: Any]
        guard let answer = fixture?["answer"] else { throw Failure(description: "tafs-balance-buy-tiers.json has no answer") }
        let said = try balance(String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self))
        try expect(said.offersTiers, "the fixture's buy.tiers reads")
        for other in [#"{"tiers":false}"#, #"{}"#, #"{"tiers":null}"#, #"{"tiers":"yes"}"#, #"{"tiers":{}}"#] {
            try expect(!(try balance(other)).offersTiers, "buy \(other)")
        }
        try expectEqual(KIFFUsage.webPlan("solo"), "solo")
        try expectEqual(KIFFUsage.webPlan("plus"), "solo_plus")
        try expectEqual(KIFFUsage.webPlan("max"), "solo_max")
        try expectEqual(KIFFUsage.webPlan("ultra"), nil)
    },
    Test("the checkout is one POST of the tier's plan, and only Stripe's own checkout page is opened", awaiting: {
        let transport = CannedTransport([(200, #"{"url":"https://checkout.stripe.com/c/pay/cs_live_1"}"#)])
        let url = try await AccountClient(transport: transport, session: tierSession).tierCheckout("max")
        try expectEqual(url.absoluteString, "https://checkout.stripe.com/c/pay/cs_live_1")
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/billing/checkout"])
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), #"{"plan":"solo_max"}"#)
        for other in ["https://evil.example/pay", "http://checkout.stripe.com/c/pay/x", "https://checkout.stripe.com.evil.example/x"] {
            do {
                _ = try await AccountClient(transport: CannedTransport([(200, #"{"url":"\#(other)"}"#)]), session: tierSession).tierCheckout("plus")
                throw Failure(description: "\(other) was opened")
            } catch let error as KIFFError {
                try expectEqual(error, KIFFError.unreadable)
            }
        }
        // A tier KIFF didn't name is never sent.
        let none = CannedTransport([])
        do {
            _ = try await AccountClient(transport: none, session: tierSession).tierCheckout("ultra")
            throw Failure(description: "ultra was sent")
        } catch is KIFFError {}
        try expectEqual(none.sent.count, 0)
    }),
    Test("a refusal is KIFF's code and its words, as sent", awaiting: {
        let body = #"{"error":"billed_by_apple","message":"Apple bills this account's plan. Change it there."}"#
        do {
            _ = try await AccountClient(transport: CannedTransport([(409, body)]), session: tierSession).tierCheckout("plus")
            throw Failure(description: "a refusal opened")
        } catch let refused as TierCheckoutRefused {
            try expectEqual(refused, TierCheckoutRefused(status: 409, code: "billed_by_apple", message: "Apple bills this account's plan. Change it there."))
        }
    }),
]
