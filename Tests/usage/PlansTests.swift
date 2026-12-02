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

/// A store with Solo, Plus and Max listed, for an account billed by `source` on `plan`.
private func usage(source: String?, plan: String? = "solo", current: String = "solo") throws -> KIFFUsage {
    let billing = source.map { #","billing":{"source":"\#($0)"}"# } ?? ""
    let plans = ["solo", "plus", "max"].map { #"{"id":"\#($0)","name":"\#($0)","line":"l","current":\#($0 == current)}"# }.joined(separator: ",")
    let planField = plan.map { #""plan":"\#($0)","# } ?? ""
    let json = #"{\#(planField)"store":{"solo_product":"s","plans":[\#(plans)]}\#(billing)}"#
    return try AccountClient.decoder.decode(KIFFUsage.self, from: Data(json.utf8))
}

let usageTierCheckoutTests: [Test] = [
    Test("Solo Plus and Max are offered on kiff.dev only while KIFF lists them and nothing bills the plan") {
        try expect(try usage(source: nil, plan: nil).sellsTiersOnWeb, "no plan yet")
        try expect(try usage(source: "none").sellsTiersOnWeb, "nothing bills it")
        for source in ["apple", "google", "stripe", "contract"] {
            try expect(!(try usage(source: source).sellsTiersOnWeb), "\(source) bills it: changed there")
        }
        for plan in ["team", "company", "internal"] {
            try expect(!(try usage(source: nil, plan: plan).sellsTiersOnWeb), "\(plan) isn't Solo")
        }
        // While KIFF's tiers are off (Solo alone): nothing offered.
        let off = try AccountClient.decoder.decode(KIFFUsage.self, from: Data(#"{"store":{"solo_product":"s","plans":[{"id":"solo","name":"Solo","line":"l","current":true}]}}"#.utf8))
        try expect(!off.sellsTiersOnWeb, "the switch is off")
        try expectEqual(KIFFUsage.webPlan("plus"), "solo_plus")
        try expectEqual(KIFFUsage.webPlan("max"), "solo_max")
        try expectEqual(KIFFUsage.webPlan("solo"), nil)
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
            _ = try await AccountClient(transport: none, session: tierSession).tierCheckout("solo")
            throw Failure(description: "solo was sent")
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
