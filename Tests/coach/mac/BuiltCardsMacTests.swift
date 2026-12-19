import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

/// A chat whose approval's connection is made and its Card, drawn from KIFF's draft `d1`, comes next.
private let builtThread = #"""
{"working":false,"items":[
  {"type":"card","card":{"key":"s1#c1","session":"s1","at":"2026-12-18T09:01:00Z","component":{"id":"c1","type":"approval","title":"Connect Stripe","grant":"g1","draft":"d1","waits":"owner","connection":{"done":true,"words":"Stripe is connected"},"signs":{"card":false}}}}
]}
"""#

/// What the security key was asked, in order: each act and its sheet's words.
private final class KeyAsks: @unchecked Sendable {
    var acts: [(KeyAct, String)] = []
    /// Whether KIFF's preview sheet was on screen when the key was asked.
    var sheetShown: [Bool] = []
}

private struct Made {
    let model: CoachModel
    let cloud: CannedTransport
    let kiff: CannedTransport
    let card: Thread.Card
    let asks: KeyAsks
}

/// Coach's chat with that card, its grant and draft read, the key and the device's signature at hand; tafs cloud answers
/// Approve with `decision` and the report with `reported`, KIFF answers with `kiff`.
@MainActor
private func make(driver: String? = nil, held: Bool = true, decision: String = BuiltCardsFixture.decision(), kiff answers: [(Int, String)],
                  sign: ((KeyAct) throws -> String)? = nil) async throws -> Made {
    // As read here: planque's digest checked, and it matched (`GrantDigest.check`).
    let all = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(BuiltCardsFixture.grant(driver: driver).utf8))
        .map { g in var g = g; g.digestMatches = true; return g }
    // Not held: the card's grant isn't in this Mac's list.
    let grants = held ? all : []
    let drawn = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(BuiltCardsFixture.drawnDraft.utf8))
    let cloud = CannedTransport([(200, setupAnswer), (200, noChats), (200, builtThread), (200, decision),
                                 (200, #"{"outcome":"answered","note":"Approved."}"#)])
    let kiff = CannedTransport(answers)
    let model = CoachModel(cloud: CloudClient(transport: cloud, session: session), sleep: { _ in },
                           grants: { grants }, drafts: { _ in drawn }, kiffAPI: kiff)
    let asks = KeyAsks()
    model.approveWithKey = { _, _ in Data() }
    model.signRequest = { _ in "t=1,v1=device" }
    model.signWithKey = { [weak model] act, title in
        asks.acts.append((act, title))
        asks.sheetShown.append(model?.builtCards != nil)
        return try sign?(act) ?? "assertion"
    }
    await model.load()
    await model.readNamed()
    guard case .loaded(_, let page) = model.state,
          let card = page.items.compactMap({ if case .card(let card, _) = $0 { return card } else { return nil } }).first else {
        throw KIFFError.unreadable
    }
    return Made(model: model, cloud: cloud, kiff: kiff, card: card, asks: asks)
}

/// The cloud's POSTs after the chat was read: Approve, then the report if any.
private func posts(_ t: CannedTransport) -> [HTTPRequest] { t.sent.filter { $0.method == "POST" } }

private func json(_ data: Data) throws -> [String: Any] {
    try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
}

/// Approve, with the preview's sheet answered `answer` once it shows. Throws if it never shows.
@MainActor
private func approve(_ m: Made, answer: Bool?) async throws {
    let running = Task { await m.model.approveCard(m.card, shown: "sha256:g1") }
    if let answer {
        var tries = 0
        while m.model.builtCards == nil, tries < 2000 { await Task.yield(); tries += 1 }
        guard m.model.builtCards != nil else { running.cancel(); throw Failure(description: "the preview's sheet never showed") }
        m.model.answerBuiltCards(answer)
    }
    await running.value
}

let coachBuiltCardsMacTests: [Test] = [
    Test("Approve says it can sign built_cards; KIFF's preview is on its own sheet before any prompt; one prompt over the exact bytes; KIFF's draft reported", awaiting: { @MainActor in
        let m = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview()), (201, #"{"id":"dr_new","status":"confirmed"}"#)])
        try expect(m.model.cardStepOffered(m.card), "the Card step is offered")
        let running = Task { await m.model.approveCard(m.card, shown: "sha256:g1") }
        var tries = 0
        while m.model.builtCards == nil, tries < 2000 { await Task.yield(); tries += 1 }
        // The sheet: KIFF's own title and lines, from this Mac's own preview; nothing asked of the key, nothing sent to KIFF but it.
        let shown = m.model.builtCards
        try expectEqual(shown?.cardTitle, "Refunds Cards")
        try expectEqual(shown?.lines, [["Refunds up to 40.50 EUR each"]])
        try expectEqual(m.asks.acts.count, 0)
        try expectEqual(m.kiff.sent.map(\.path), ["/v1/me/agent-drafts/preview"])
        m.model.answerBuiltCards(true)
        await running.value
        let bytes = try BuiltCardsFixture.signed()
        // Approve said it can, over the draft and version drawn.
        let asked = try json(posts(m.cloud)[0].body)
        try expectEqual(asked["can"] as? [String], ["built_cards"])
        try expectEqual(asked["shown_draft"] as? String, "v3")
        // One prompt, after the sheet closed, over exactly the canonical bytes previewed, named by tafs cloud's reason.
        try expectEqual(m.asks.acts.count, 1)
        try expectEqual(m.asks.acts.first?.0, KeyAct.submitBuiltCards(body: bytes))
        try expectEqual(m.asks.acts.first?.1, "Give Refunds its Cards")
        try expectEqual(m.asks.sheetShown, [false])
        // KIFF got the preview and the draft, the same bytes, the draft with the key's assertion alone.
        try expectEqual(m.kiff.sent.map(\.path), ["/v1/me/agent-drafts/preview", "/v1/me/agent-drafts"])
        try expectEqual(m.kiff.sent.map(\.body), [bytes, bytes])
        try expectEqual(m.kiff.sent[1].headers["KIFF-Passkey-Assertion"], "assertion")
        // What came of it, signed by the device key: confirmed, naming KIFF's new draft.
        let report = posts(m.cloud)[1]
        try expectEqual(report.path, "/v1/tafs/taf-coach/components/c1/approval/ask_b")
        try expectEqual(String(decoding: report.body, as: UTF8.self), #"{"draft":"dr_new","result":"confirmed","session":"s1"}"#)
        try expectEqual(report.headers["KIFF-Device-Signature"], "t=1,v1=device")
        try expect(m.model.notAnswered[m.card.key] == nil, "no note")
    }),
    Test("on the owner's own Chrome Approve never says built_cards, and an ask for it anyway is never previewed, signed or reported", awaiting: { @MainActor in
        let m = try await make(driver: "extension", kiff: [(200, BuiltCardsFixture.kiffPreview())])
        try await approve(m, answer: nil)
        try expect(try json(posts(m.cloud)[0].body).keys.contains("can") == false, "no can")
        try expectEqual(posts(m.cloud).count, 1)
        try expectEqual(m.kiff.sent.count, 0)
        try expectEqual(m.asks.acts.count, 0)
        try expectEqual(m.model.notAnswered[m.card.key], Words.app("approval.device_can_not_approve_approve"))
    }),
    Test("a grant this Mac doesn't hold offers nothing built: Approve never says built_cards, and an ask for it is never signed", awaiting: { @MainActor in
        let m = try await make(held: false, kiff: [(200, BuiltCardsFixture.kiffPreview())])
        try expect(m.model.grant(for: m.card) == nil, "not in this Mac's list")
        try await approve(m, answer: nil)
        try expect(try json(posts(m.cloud)[0].body).keys.contains("can") == false, "no can")
        try expectEqual(posts(m.cloud).count, 1)
        try expectEqual(m.kiff.sent.count, 0)
        try expectEqual(m.asks.acts.count, 0)
    }),
    Test("without the security key's assertion at hand, Approve says nothing of built_cards", awaiting: { @MainActor in
        let m = try await make(decision: #"{"outcome":"answered","note":"Approved."}"#, kiff: [])
        m.model.signWithKey = nil
        try await approve(m, answer: nil)
        try expect(try json(posts(m.cloud)[0].body).keys.contains("can") == false, "no can")
    }),
    Test("Cancel on KIFF's sheet asks no key, sends nothing to KIFF's draft route and reports nothing", awaiting: { @MainActor in
        let m = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview())])
        try await approve(m, answer: false)
        try expectEqual(m.asks.acts.count, 0)
        try expectEqual(m.kiff.sent.map(\.path), ["/v1/me/agent-drafts/preview"])
        try expectEqual(posts(m.cloud).count, 1)
        try expectEqual(m.model.notAnswered[m.card.key], Words.app("approval.cancelled"))
    }),
    Test("a key that didn't sign reports nothing; only a refusal after the signature is reported failed", awaiting: { @MainActor in
        let closed = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview())], sign: { _ in throw CancellationError() })
        try await approve(closed, answer: true)
        try expectEqual(closed.kiff.sent.map(\.path), ["/v1/me/agent-drafts/preview"])
        try expectEqual(posts(closed.cloud).count, 1)
        try expectEqual(closed.model.notAnswered[closed.card.key], Words.app("approval.cancelled"))
        let phone = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview())], sign: { _ in throw ApproveOnPhone() })
        try await approve(phone, answer: true)
        try expectEqual(posts(phone.cloud).count, 1)
        let refused = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview()), (403, #"{"error":"critical_key_required"}"#)])
        try await approve(refused, answer: true)
        try expectEqual(refused.asks.acts.count, 1)
        try expectEqual(posts(refused.cloud).count, 2)
        let report = try json(posts(refused.cloud)[1].body)
        try expectEqual(report["result"] as? String, "failed")
        try expect(report["draft"] == nil, "no draft named")
        let unnamed = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview()), (201, #"{"id":" "}"#)])
        try await approve(unnamed, answer: true)
        try expectEqual(try json(posts(unnamed.cloud)[1].body)["result"] as? String, "failed")
    }),
    Test("an ask refused before signing only notes the card: no sheet, no prompt, no report", awaiting: { @MainActor in
        // Another agent's draft, a preview that failed, KIFF's words missing, another route: each said on the card, nothing more.
        let cases: [(String, [(Int, String)], String)] = [
            (BuiltCardsFixture.decision(BuiltCardsFixture.askJSON(body: BuiltCardsFixture.body(agent: "other", subject: "other"))),
             [(200, BuiltCardsFixture.kiffPreview())], "approval.device_can_not_approve_approve"),
            (BuiltCardsFixture.decision(), [(500, "")], "approval.device_can_not_approve_approve"),
            (BuiltCardsFixture.decision(), [(200, BuiltCardsFixture.kiffPreview(title: nil))], "approval.card_words_missing"),
            (BuiltCardsFixture.decision(), [(200, BuiltCardsFixture.kiffPreview(lines: #"[" "]"#))], "approval.card_words_missing"),
            (BuiltCardsFixture.decision(BuiltCardsFixture.askJSON(path: "/v1/me/mandates")), [], "approval.device_can_not_approve_approve"),
            (BuiltCardsFixture.decision(BuiltCardsFixture.askJSON(scheme: "kiff.requests.v1")), [], "approval.device_can_not_approve_approve"),
        ]
        for (decision, kiff, note) in cases {
            let m = try await make(decision: decision, kiff: kiff)
            try await approve(m, answer: nil)
            try expect(m.model.builtCards == nil, "no sheet")
            try expectEqual(m.asks.acts.count, 0)
            try expectEqual(m.kiff.sent.filter { $0.path == "/v1/me/agent-drafts" }.count, 0)
            try expectEqual(posts(m.cloud).count, 1)
            try expectEqual(m.model.notAnswered[m.card.key], Words.app(note))
        }
    }),
    Test("a sign-out while KIFF's sheet is open answers it Cancel: nothing is signed or sent", awaiting: { @MainActor in
        let m = try await make(kiff: [(200, BuiltCardsFixture.kiffPreview())])
        let running = Task { await m.model.approveCard(m.card, shown: "sha256:g1") }
        var tries = 0
        while m.model.builtCards == nil, tries < 2000 { await Task.yield(); tries += 1 }
        try expect(m.model.builtCards != nil, "the sheet")
        m.model.signedOut()
        await running.value
        try expect(m.model.builtCards == nil, "closed")
        try expectEqual(m.asks.acts.count, 0)
        try expectEqual(posts(m.cloud).count, 1)
    }),
]
