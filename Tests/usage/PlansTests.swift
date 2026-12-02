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
        try expectEqual(store.plans[0].changeNote, nil)
        try expectEqual(store.plans[1].changeNote, "Your new monthly credits start now.")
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
