import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev1")

/// An approval card's Card step on this Mac (`SetupApproval`), as the iPad's `approve(_:shown:shownDraft:)` for `cards`:
/// only that step is ever signed here, and only with the message this Mac builds itself.
let coachSetupApprovalTests: [Test] = [
    Test("the Card step is signed only for the draft and version drawn, with exactly the message this Mac builds") {
        let ask = SetupApproval.Decision.Ask(id: "a1", step: "cards", message: "tafs.cards.v1|t1|d1|v7", reason: "Approve the Card",
                                             kiff: .init(draft: "d1", version: "v7"))
        try expect(SetupApproval.signsHere(ask, draft: "d1", shownDraft: "v7", tenant: "t1"), "the card's own Card step")
        try expect(!SetupApproval.signsHere(ask, draft: "d1", shownDraft: "v8", tenant: "t1"), "another version than drawn")
        try expect(!SetupApproval.signsHere(ask, draft: "d2", shownDraft: "v7", tenant: "t1"), "another draft")
        try expect(!SetupApproval.signsHere(ask, draft: "d1", shownDraft: "v7", tenant: "t2"), "another account")
        var other = ask; other = .init(id: "a1", step: "cards", message: "tafs.cards.v1|t1|d1|v7|x", reason: "", kiff: ask.kiff)
        try expect(!SetupApproval.signsHere(other, draft: "d1", shownDraft: "v7", tenant: "t1"), "a message that isn't this Mac's")
        let connect = SetupApproval.Decision.Ask(id: "a2", step: "connect", message: "tafs.connect.v1|t1|g1|dig", reason: "", kiff: nil)
        try expect(!SetupApproval.signsHere(connect, draft: "d1", shownDraft: "v7", tenant: "t1"), "never the connection's step")
    },
    Test("Approve is offered only once the connection is made and the Card comes next, drawn from a draft at a version") {
        try expect(SetupApproval.offered(connected: true, cardNext: true, draft: "d1", shownDraft: "v7"), "the Card step")
        try expect(!SetupApproval.offered(connected: false, cardNext: true, draft: "d1", shownDraft: "v7"), "the connection first, on the phone")
        try expect(!SetupApproval.offered(connected: true, cardNext: false, draft: "d1", shownDraft: "v7"), "a Card signed with the connection")
        try expect(!SetupApproval.offered(connected: true, cardNext: true, draft: nil, shownDraft: nil), "no Card drawn")
    },
    Test("a taf with no app: Approve is offered on its draft alone, and the ask carries no grant key at all", awaiting: {
        // tafs cloud's mark (docs/chat.md): a door-only card's fingerprint signs the Card itself, `signs.card == true`.
        // A card that only lacks a grant (an older shape, a read that dropped it) is never offered on that alone.
        try expect(SetupApproval.offered(connected: false, cardNext: false, draft: "d1", shownDraft: "v7", noApp: true, signsCard: true, draftHasNoCards: true), "marked: signs the Card, drawn")
        try expect(!SetupApproval.offered(connected: false, cardNext: false, draft: "d1", shownDraft: "v7", noApp: true, draftHasNoCards: true), "no mark from tafs cloud")
        try expect(!SetupApproval.offered(connected: false, cardNext: false, draft: "d1", shownDraft: "v7", noApp: true, signsCard: true), "the drawn draft has a Card")
        try expect(!SetupApproval.offered(connected: false, cardNext: true, draft: "d1", shownDraft: "v7", noApp: true), "card: false (connection first) isn't a no-app card's mark")
        try expect(!SetupApproval.offered(connected: false, cardNext: false, draft: "d1", shownDraft: nil, noApp: true, signsCard: true, draftHasNoCards: true), "not drawn yet")
        try expect(!SetupApproval.offered(connected: false, cardNext: false, draft: nil, shownDraft: nil, noApp: true, signsCard: true, draftHasNoCards: true), "no draft")
        let transport = CannedTransport([(200, #"{"outcome":"answered","note":"Approved."}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        _ = try await cloud.approval(taf: "setup/1", component: "c1", body: .init(grant: nil, draft: "d1", shownDraft: "v7", session: "s1"), proof: nil)
        let sent = try JSONSerialization.jsonObject(with: transport.sent[0].body) as? [String: Any]
        try expect(sent?.keys.contains("grant") == false, "no grant key, not even null")
        try expectEqual(sent?["draft"] as? String, "d1")
        try expectEqual(sent?["shown_draft"] as? String, "v7")
        // The signing check is the same: only the Card step, for this draft at this version, with this Mac's message.
        let ask = SetupApproval.Decision.Ask(id: "a1", step: "cards", message: "tafs.cards.v1|t1|d1|v7", reason: "", kiff: .init(draft: "d1", version: "v7"))
        try expect(SetupApproval.signsHere(ask, draft: "d1", shownDraft: "v7", tenant: "t1"), "signed as a cards step")
    }),
    Test("the ask and the report go to tafs cloud's approval routes, the report signed over the exact bytes sent", awaiting: {
        let decision = #"{"outcome":"sign","ask":{"id":"a1","step":"cards","message":"tafs.cards.v1|t1|d1|v7","reason":"Approve","kiff":{"draft":"d1","version":"v7"}},"session":"s1"}"#
        let done = #"{"outcome":"answered","note":"Approved."}"#
        let transport = CannedTransport([(200, decision), (200, done)])
        let cloud = CloudClient(transport: transport, session: session)
        let asked = try await cloud.approval(taf: "setup/1", component: "c1", body: .init(grant: "g1", draft: "d1", shownDraft: "v7", session: "s1"),
                                             proof: "t=1,v1=p,d=dev1")
        try expectEqual(asked.outcome, "sign")
        try expectEqual(asked.ask?.kiff, .init(draft: "d1", version: "v7"))
        var signed: HTTPRequest?
        let reported = try await cloud.approvalReport(taf: "setup/1", component: "c1", ask: "a1", body: .init(result: "confirmed", session: "s1"),
                                                      proof: "t=2,v1=q,d=dev1", sign: { signed = $0; return "t=3,v1=sig" })
        try expectEqual(reported.note, "Approved.")
        let sent = transport.sent
        try expectEqual(sent.map(\.path), ["/v1/tafs/setup%2F1/components/c1/approval", "/v1/tafs/setup%2F1/components/c1/approval/a1"])
        try expectEqual(sent[0].headers["Planque-Device-Signature"], "t=1,v1=p,d=dev1")
        try expectEqual(sent[1].headers["KIFF-Device-Signature"], "t=3,v1=sig")
        try expectEqual(sent[1].headers["Planque-Device-Signature"], "t=2,v1=q,d=dev1")
        try expectEqual(signed?.body, sent[1].body)
        try expectEqual(String(decoding: sent[1].body, as: UTF8.self), #"{"result":"confirmed","session":"s1"}"#)
    }),
    // A taf with no app, against the table every app reads (kiff/tafs `vectors/approve-offered.json`, at the pin), as the
    // iPhone's `ApproveOfferedVectorTests`: each row's approval card as tafs cloud sends it (read as this Mac's thread reads
    // it), KIFF's draft as this Mac read it (null: not read), and whether `SetupApproval.noAppApprovable` offers Approve. A
    // false row offered here would sign what no one drew.
    Test("vectors/approve-offered.json: a no-app card offers Approve only on the row the table approves") {
        let url = URL(fileURLWithPath: ".shared/vectors/approve-offered.json")
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        let rows = vector?["rows"] as? [[String: Any]] ?? []
        try expect(rows.count >= 16, "the table has its rows: \(rows.count)")
        var approved = 0
        for row in rows {
            let name = row["name"] as? String ?? "?"
            guard let component = row["card"] as? [String: Any], let want = row["no_app_approve"] as? Bool else {
                throw Failure(description: "\(name): a row this reader can't read")
            }
            let item: [String: Any] = ["type": "card", "card": ["key": "s1#ap1", "session": "s1", "component": component]]
            let page = try JSONDecoder().decode(Thread.Page.self, from: JSONSerialization.data(withJSONObject: ["items": [item]]))
            guard let card = page.cards.first else { throw Failure(description: "\(name): no card read") }
            let draft = try (row["draft"] as? [String: Any]).map {
                try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: $0))
            }
            try expect(SetupApproval.noAppApprovable(card, draft: draft) == want, name)
            if want { approved += 1 }
        }
        try expectEqual(approved, 1)
        // Only a draft that's still a draft, as tafs cloud takes it (qa-kiff's should): the table's approving row with its
        // draft discarded, confirming, failed or of a status this Mac doesn't know offers nothing.
        let one = try XCTUnwrapRow(rows.first { $0["no_app_approve"] as? Bool == true })
        for status in ["discarded", "confirming", "failed", "rolling_back", "something_new"] {
            var d = one["draft"] as? [String: Any] ?? [:]; d["status"] = status
            let item: [String: Any] = ["type": "card", "card": ["key": "s1#ap1", "session": "s1", "component": one["card"] ?? [:]]]
            let page = try JSONDecoder().decode(Thread.Page.self, from: JSONSerialization.data(withJSONObject: ["items": [item]]))
            guard let card = page.cards.first else { throw Failure(description: "no card read") }
            let draft = try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: d))
            try expect(!SetupApproval.noAppApprovable(card, draft: draft), "a \(status) draft")
        }
    },
]

/// The shared approval flow (kiff/tafs contracts/flows/approval.json, at the pin), as a computer runs it: this Mac never
/// taps. Whatever a card's `takes` or KIFF's `confirm_key`, the one step it signs is the Card's (`cards`), with its
/// security key and exactly the message it builds itself; every other step (`connect`, `key_and_cards`,
/// `tools_and_cards`) stays the phone's and is never signed here.
let coachApprovalFlowTests: [Test] = [
    Test("contracts/flows/approval.json: this Mac signs only the Card's step, with its security key, never as a tap") {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/flows/approval.json"))
        let flow = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        // Every part of the file is one this runner reads, or one a computer has no say in, named here: a key it doesn't
        // know fails it, so a new case shape is read before it's passed.
        // - `reports` are tafs cloud's codes for a report; its own runner checks them, and this Mac acts on none.
        // - `open` is a question for the phones (what a phone does after `window_required`).
        // - A card's `confirm_key`, `takes` and `phone` decide a phone's tap or fingerprint; a computer never taps, so
        //   none of them changes what this Mac signs (`signsHere` reads the step alone).
        try expectEqual(Set(flow.map { Array($0.keys) } ?? []), Set(["flow", "about", "rule", "cards", "reports", "open"]))
        let rule = flow?["rule"] as? String ?? ""
        try expect(rule.contains("A computer (macOS, Windows, Linux) never taps"), "the flow's rule for a computer")
        let cards = flow?["cards"] as? [[String: Any]] ?? []
        try expect(!cards.isEmpty, "the flow's cards")
        for card in cards {
            let id = card["id"] as? String ?? "?"
            let given = card["given"] as? [String: Any] ?? [:], expected = card["expect"] as? [String: Any] ?? [:]
            try expect(Set(card.keys).isSubset(of: ["id", "given", "expect"]), "\(id): a card's parts")
            try expect(Set(given.keys).isSubset(of: ["step", "confirm_key"]), "\(id): given \(given.keys.sorted())")
            try expect(Set(expected.keys).isSubset(of: ["takes", "phone"]), "\(id): expect \(expected.keys.sorted())")
            let step = given["step"] as? String ?? ""
            // The message this Mac would build for the step, if it were the Card's.
            let ask = SetupApproval.Decision.Ask(id: id, step: step, message: SetupApproval.cardsMessage(tenant: "t1", draft: "d1", version: "v7"),
                                                 reason: "", kiff: .init(draft: "d1", version: "v7"))
            try expectEqual(SetupApproval.signsHere(ask, draft: "d1", shownDraft: "v7", tenant: "t1"), step == "cards")
        }
        try expect(cards.contains { ($0["given"] as? [String: Any])?["step"] as? String == "cards" }, "the flow names the Card's step")
        try expect(cards.contains { ($0["given"] as? [String: Any])?["step"] as? String != "cards" }, "and steps that stay the phone's")
    },
]

/// The row a test needs from the table, or a failure naming it.
private func XCTUnwrapRow(_ row: [String: Any]?) throws -> [String: Any] {
    guard let row else { throw Failure(description: "the table has no approving row") }
    return row
}
