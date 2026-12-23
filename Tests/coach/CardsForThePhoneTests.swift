import Foundation

/// The shared table of which of Coach's cards a computer that can't sign hands to the phone (`vectors/cards-for-the-phone.json`),
/// every row of `cards`, as this Mac decides it: the connection's approve (`SetupApproval.grantAskable`), the taf's Card
/// (`SetupApproval.phoneCardAsk`), told of a Card signed already, or nothing. Each computer and both phones read the same rows.
private func table() throws -> [[String: Any]] {
    let url = URL(fileURLWithPath: ".shared/vectors/cards-for-the-phone.json")
    let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
    guard let rows = vector?["cards"] as? [[String: Any]] else { throw Failure(description: "the table has no cards") }
    return rows
}

/// The rows this Mac doesn't follow yet, each with why. Each must still differ here, so the change that closes one takes it
/// off this list.
private let gaps: [String: String] = [
    "N1": "a taf with no app and no Card: the phones people have draw no computer's ask for it, so it would end there",
]

/// What the phone is asked for on the row's card, as this Mac decides it.
private func asks(_ row: [String: Any]) throws -> String? {
    let thread = row["thread"] as? [[String: Any]] ?? []
    let items: [[String: Any]] = thread.map { entry in
        let component = entry["component"] as? [String: Any] ?? [:]
        var card: [String: Any] = ["key": "\(entry["session"] ?? "s1")#\(component["id"] ?? "")", "component": component]
        for key in ["session", "at", "answer"] { if let value = entry[key] { card[key] = value } }
        return ["type": "card", "card": card]
    }
    let page = try JSONDecoder().decode(Thread.Page.self, from: JSONSerialization.data(withJSONObject: ["items": items]))
    guard let id = row["card"] as? String, let card = page.cards.first(where: { $0.id == id }) else {
        throw Failure(description: "\(row["name"] ?? "a row"): its card isn't read")
    }
    var grant: AppConnections.Grant?
    if let listed = row["grant"] as? [String: Any] {
        let body = try JSONSerialization.data(withJSONObject: ["grants": [listed]])
        var grants: [AppConnections.Grant?] = try AccountClient.decoder.decode([AppConnections.Grant].self,
            from: JSONSerialization.data(withJSONObject: [listed])).map { $0 }
        GrantDigest.check(&grants, answer: body, sha256: testSHA256)
        grant = grants.first ?? nil
    }
    let draft = try (row["draft"] as? [String: Any]).map {
        try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: $0))
    }
    let replaced = page.replaced(card)
    if SetupApproval.grantAskable(card, grant: grant, replaced: replaced) { return "connection" }
    let state = ApprovalLines.state(card, grant: grant)
    guard SetupApproval.phoneCardAsk(card, state: state, replaced: replaced, grant: grant, draft: draft, picksKinds: false) else { return nil }
    return draft?.signed == true ? "told" : "card"
}

let coachCardsForThePhoneTests: [Test] = [
    Test("every card of the shared table is asked of the phone as it says, but for the gaps named here") {
        let rows = try table()
        try expect(rows.count >= 32, "\(rows.count) rows")
        var failed: [String] = []
        var gapped = 0
        for row in rows {
            let name = row["name"] as? String ?? "?"
            let want = row["asks"] as? String
            let got = try asks(row)
            let gap = gaps[String(name.split(separator: " ").first ?? "")] != nil
            if gap { gapped += 1 }
            if (got == want) == gap {
                failed.append(gap ? "\(name): this gap is closed, take it off the gaps" : "\(name): \(got ?? "nothing") asked, the table says \(want ?? "nothing")")
            }
        }
        try expect(failed.isEmpty, failed.joined(separator: "\n"))
        try expectEqual(gapped, gaps.count)
        // The table holds every answer there is, so a rule that always says the same fails.
        for answer in ["connection", "card", "told", nil] as [String?] {
            try expect(rows.contains { ($0["asks"] as? String) == answer }, "the table has \(answer ?? "nothing")")
        }
    },
]
