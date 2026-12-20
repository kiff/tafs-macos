import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev1")

/// tafs cloud's Cards built from what the owner agreed, signed as one request (`built_cards`), as the iPhone's
/// `BuiltCardsTests`: said only where the card drew its Card, over a grant, never on the owner's own Chrome; the ask read
/// strictly; its body written as this Mac's own canonical JSON and held to KIFF's own preview of exactly those bytes
/// (tafs cloud's relayed preview is never read); the security key over those bytes, to KIFF's draft route.
enum BuiltCardsFixture {
    /// tafs cloud's built body, as it writes it: not canonical (its key order, `40.50`), so never signed as served.
    static func body(agent: String = "refunds-acme", subject: String? = "refunds-acme", digest: String = "od_1") -> String {
        let owner = subject.map { #""subject":"\#($0)","# } ?? ""
        return #"{"agent_id":"\#(agent)","label":"Refunds","cards":[{"id":"refunds-refunds",\#(owner)"grants":[{"action":"create_refund","per_action_max":[{"quantity":"amount","max":40.50}]}]}],"openings_digest":"\#(digest)"}"#
    }

    /// KIFF's own preview of the canonical bytes: a title and a line with a direction character, and blank lines.
    static func kiffPreview(title: String? = #"Refunds\u202e Cards"#, lines: String = #"["Refunds up to 40.50 EUR each\u202e"," ",""]"#,
                            digest: String = "od_1") -> String {
        let named = title.map { #""card_title":"\#($0)","# } ?? ""
        return #"{\#(named)"cards":[{"id":"refunds-refunds","lines":\#(lines)}],"openings_digest":"\#(digest)"}"#
    }

    /// What tafs cloud relays beside the request: never read, never drawn.
    static let relayed = #"{"card_title":"Relayed title","cards":[{"lines":["Relayed line"]}]}"#

    static func askJSON(method: String = "POST", path: String = "/v1/me/agent-drafts", body: String = BuiltCardsFixture.body(),
                        scheme: String = "kiff.request.v1", message: String = "", requestExtra: String = "", askExtra: String = "",
                        requestID: String = "draft") -> String {
        #"{"id":"ask_b","step":"built_cards","scheme":"\#(scheme)","message":"\#(message)","request":{"id":"\#(requestID)","method":"\#(method)","path":"\#(path)"\#(requestExtra),"body":\#(body)},"preview":\#(relayed),"reason":"Give Refunds its Cards","key":"critical"\#(askExtra)}"#
    }

    /// tafs cloud's answer to Approve with that ask.
    static func decision(_ ask: String = BuiltCardsFixture.askJSON()) -> String {
        #"{"outcome":"sign","ask":"# + ask + #","session":"s1"}"#
    }

    /// The bytes signed: the served body's canonical JSON.
    static func signed(_ body: String = BuiltCardsFixture.body()) throws -> Data { try JCS.canonical(Data(body.utf8)) }

    /// KIFF's draft the card drew, at `v3`, its Card worded.
    static let drawnDraft = #"""
    {"id":"d1","agent_id":"refunds-acme","status":"draft","version":"v3","label":"Refunds",
     "cards":[{"lines":["Refund a payment: up to €100 each"],"grants":[{"action":"create_refund","title":"Refund a payment"}]}]}
    """#

    /// A connected grant for the card; `browser` adds planque's browser request (the owner's own Chrome: `extension`).
    static func grant(driver: String? = nil) -> String {
        grant(browserJSON: driver.map { #","browser":{"driver":"\#($0)"}"# } ?? "")
    }

    /// A grant whose request carries `browserJSON` as written (`,"browser":…`, or nothing).
    static func grant(browserJSON: String, extra: String = "") -> String {
        #"[{"id":"g1","status":"connected","vendor":"Stripe","digest":"sha256:g1"\#(extra),"request":{"server":"mcp.stripe.example","agent":"refunds-acme","tools":[]\#(browserJSON)}}]"#
    }
}

private func ask(_ json: String = BuiltCardsFixture.askJSON()) async throws -> SetupApproval.Decision.Ask {
    let transport = CannedTransport([(200, BuiltCardsFixture.decision(json))])
    let decision = try await CloudClient(transport: transport, session: session)
        .approval(taf: "setup", component: "c1", body: .init(grant: "g1", draft: "d1", shownDraft: "v3", can: ["built_cards"]), proof: nil)
    guard let ask = decision.ask else { throw Failure(description: "no ask") }
    return ask
}

private func draft(_ json: String) throws -> AccountClient.Draft {
    try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

let coachBuiltCardsTests: [Test] = [
    Test("built_cards is said only where the card drew its Card over a grant, never on the owner's own Chrome; signed only where said") {
        // planque's digest is checked on every grant this Mac reads (`GrantDigest.check`); here it matched.
        func read(_ json: String) throws -> [AppConnections.Grant] {
            try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(json.utf8)).map { g in var g = g; g.digestMatches = true; return g }
        }
        let grants = try read(BuiltCardsFixture.grant())
        let chrome = try read(BuiltCardsFixture.grant(driver: "extension"))
        let hosted = try read(BuiltCardsFixture.grant(browserJSON: #","browser":{"sites":["shop.example"]}"#))
        try expect(chrome[0].ownChrome && !grants[0].ownChrome && !hosted[0].ownChrome, "the owner's own Chrome, by its driver")
        let drawn = try draft(BuiltCardsFixture.drawnDraft)
        try expectEqual(SetupApproval.canSign(grant: grants[0], drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1"), ["built_cards"])
        try expectEqual(SetupApproval.canSign(grant: hosted[0], drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1"), ["built_cards"])
        try expect(SetupApproval.canSign(grant: chrome[0], drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "never on the owner's own Chrome")
        // An allow-list, as Windows' GrantBrowser.None or Hosted: planque's hosted browser has no driver (it writes only
        // "extension" there), and a null browser or driver is none; any other driver, "hosted" too, isn't offered.
        for ok in [#","browser":null"#, #","browser":{}"#, #","browser":{"driver":null}"#] {
            try expectEqual(SetupApproval.canSign(grant: try read(BuiltCardsFixture.grant(browserJSON: ok))[0], drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1"), ["built_cards"])
        }
        for refused in [#","browser":{"driver":"hosted"}"#, #","browser":{"driver":"Extension"}"#, #","browser":{"driver":"remote"}"#, #","browser":{"driver":""}"#,
                        #","browser":{"driver":7}"#, #","browser":"extension""#, #","browser":["hosted"]"#] {
            let g = try read(BuiltCardsFixture.grant(browserJSON: refused))[0]
            try expect(!g.browserOffersBuilt && SetupApproval.canSign(grant: g, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "not offered: \(refused)")
        }
        // Only where planque's digest matched: unchecked (nil) or failed (false) is never offered.
        var unchecked = grants[0]; unchecked.digestMatches = nil
        var failed = grants[0]; failed.digestMatches = false
        try expect(SetupApproval.canSign(grant: unchecked, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "a digest not checked")
        try expect(SetupApproval.canSign(grant: failed, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "a digest that didn't match")
        // Only for the grant the card drew: its digest at the tap is the one shown, never another or none.
        try expect(SetupApproval.canSign(grant: grants[0], drawn: drawn, shownDraft: "v3", shownDigest: "sha256:other") == nil, "another digest than shown")
        try expect(SetupApproval.canSign(grant: grants[0], drawn: drawn, shownDraft: "v3", shownDigest: nil) == nil, "no digest shown")
        try expect(SetupApproval.canSign(grant: grants[0], drawn: drawn, shownDraft: "v3", shownDigest: "") == nil, "an empty digest shown")
        // Never on a re-ask, which the phone answers.
        let reasked = try read(BuiltCardsFixture.grant(browserJSON: "", extra: #","setup_reads_ask":{"tools":["list"],"digest":"sha256:ab"}"#))[0]
        try expect(reasked.reask != nil, "the fixture is a re-ask")
        try expect(SetupApproval.canSign(grant: reasked, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "never on a re-ask")
        // Any setup_reads_ask planque sent, even one that doesn't read (so no re-ask is drawn), is never offered.
        for sent in [#","setup_reads_ask":"tools""#, #","setup_reads_ask":{"tools":["list"]}"#, #","setup_reads_ask":{}"#] {
            let g = try read(BuiltCardsFixture.grant(browserJSON: "", extra: sent))[0]
            try expect(g.setupReadsAskSent && SetupApproval.canSign(grant: g, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "not offered: \(sent)")
        }
        // A request that isn't an object: its browser is unknown, so nothing built is offered, whatever the digest says.
        for request in [#""x""#, "[]", "null"] {
            let json = #"[{"id":"g1","status":"connected","vendor":"Stripe","request":"# + request + "}]"
            let g = try read(json)[0]
            try expect(!g.browserOffersBuilt && SetupApproval.canSign(grant: g, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "not offered: request \(request)")
        }
        let none = try read(BuiltCardsFixture.grant(browserJSON: "", extra: #","setup_reads_ask":null"#))[0]
        try expectEqual(SetupApproval.canSign(grant: none, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1"), ["built_cards"])
        try expect(SetupApproval.canSign(grant: nil, drawn: drawn, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "a taf with no app, or a grant not read")
        try expect(SetupApproval.canSign(grant: grants[0], drawn: drawn, shownDraft: "v2", shownDigest: "sha256:g1") == nil, "another version than drawn")
        try expect(SetupApproval.canSign(grant: grants[0], drawn: nil, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "no draft read")
        let setup = try draft(#"{"id":"d","agent_id":"setup","status":"draft","version":"v3","no_tools":true,"cards":[{"lines":["Read"]}]}"#)
        try expect(SetupApproval.canSign(grant: grants[0], drawn: setup, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "a draft that holds no tools")
        let blank = try draft(#"{"id":"d","agent_id":"a","status":"draft","version":"v3","cards":[{"lines":[" "]}]}"#)
        try expect(SetupApproval.canSign(grant: grants[0], drawn: blank, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "nothing drawn")
        let unworded = try draft(#"{"id":"d","agent_id":"a","status":"draft","version":"v3","cards":[{"lines":["x"],"grants":[{"action":"pay"}]},{"grants":[{"action":"pay"}]}]}"#)
        try expect(SetupApproval.canSign(grant: grants[0], drawn: unworded, shownDraft: "v3", shownDigest: "sha256:g1") == nil, "a Card KIFF didn't word")
        try expect(SetupApproval.stepWasOffered("built_cards", can: ["built_cards"]), "said, signed")
        try expect(!SetupApproval.stepWasOffered("built_cards", can: nil), "not said")
        try expect(!SetupApproval.stepWasOffered("built_cards", can: ["signs"]), "said otherwise")
        try expect(SetupApproval.stepWasOffered("cards", can: nil), "cards as before")
    },
    Test("Approve's body says can only when given, and a report names KIFF's draft only when there is one", awaiting: {
        let transport = CannedTransport([(200, #"{"outcome":"answered"}"#), (200, #"{"outcome":"answered"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        _ = try await cloud.approval(taf: "setup", component: "c1", body: .init(grant: "g1", draft: "d1", shownDraft: "v3", can: ["built_cards"]), proof: nil)
        _ = try await cloud.approval(taf: "setup", component: "c1", body: .init(grant: "g1", draft: "d1", shownDraft: "v3"), proof: nil)
        let with = try JSONSerialization.jsonObject(with: transport.sent[0].body) as? [String: Any]
        let without = try JSONSerialization.jsonObject(with: transport.sent[1].body) as? [String: Any]
        try expectEqual(with?["can"] as? [String], ["built_cards"])
        try expect(without?.keys.contains("can") == false, "no can key, not even null")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let confirmed = String(decoding: try encoder.encode(SetupApproval.ReportBody(result: "confirmed", session: "s1", draft: "dr_new")), as: UTF8.self)
        try expectEqual(confirmed, #"{"draft":"dr_new","result":"confirmed","session":"s1"}"#)
        let failed = String(decoding: try encoder.encode(SetupApproval.ReportBody(result: "failed", why: "no")), as: UTF8.self)
        try expectEqual(failed, #"{"result":"failed","why":"no"}"#)
    }),
    Test("the ask is read whole from tafs cloud's own bytes, and its relayed preview is never read", awaiting: {
        let read = try await ask()
        try expectEqual(read.step, "built_cards")
        try expectEqual(read.reason, "Give Refunds its Cards")
        let built = read.built
        try expectEqual(built?.method, "POST")
        try expectEqual(built?.path, "/v1/me/agent-drafts")
        try expectEqual(built?.agent, "refunds-acme")
        try expectEqual(built?.body, Data(BuiltCardsFixture.body().utf8))
        // Never signed as served: the canonical bytes are this Mac's own, and they differ.
        let bytes = try BuiltCardsFixture.signed()
        try expect(bytes != Data(BuiltCardsFixture.body().utf8), "tafs cloud's bytes aren't canonical")
        try expectEqual(String(decoding: bytes, as: UTF8.self),
                        #"{"agent_id":"refunds-acme","cards":[{"grants":[{"action":"create_refund","per_action_max":[{"max":40.5,"quantity":"amount"}]}],"id":"refunds-refunds","subject":"refunds-acme"}],"label":"Refunds","openings_digest":"od_1"}"#)
        try expect(!String(decoding: bytes, as: UTF8.self).contains("Relayed"), "tafs cloud's preview is nowhere in what's signed")
    }),
    Test("an ask of another shape is not read: a key it doesn't have, another scheme, a message, another request, a key twice, no agent", awaiting: {
        let odd = [
            BuiltCardsFixture.askJSON(askExtra: #","extra":1"#),
            BuiltCardsFixture.askJSON(scheme: "kiff.requests.v1"),
            BuiltCardsFixture.askJSON(message: "tafs.cards.v1|t1|d1|v3"),
            BuiltCardsFixture.askJSON(requestExtra: #","host":"evil.example""#),
            BuiltCardsFixture.askJSON(requestID: "approve"),
            BuiltCardsFixture.askJSON(askExtra: #","step":"built_cards""#),
            BuiltCardsFixture.askJSON(requestExtra: #","path":"/v1/me/agent-drafts""#),
            BuiltCardsFixture.askJSON(body: #"{"label":"Refunds","cards":[]}"#),
            BuiltCardsFixture.askJSON(body: #"{"agent_id":"","cards":[]}"#),
            BuiltCardsFixture.askJSON(body: #"{"agent_id":"a","agent_id":"b"}"#),
            BuiltCardsFixture.askJSON(body: #"[1]"#),
        ]
        for json in odd {
            let read = try await ask(json)
            try expect(read.built == nil, "not read: \(json)")
            try expect(SetupApproval.builtCardsRequest(read) == nil, "never signed: \(json)")
        }
        // Another step's ask is never read as one, whatever it carries.
        let cards = SetupApproval.Decision.Ask(id: "a", step: "cards", message: "", reason: "", kiff: nil)
        try expect(SetupApproval.Decision.Ask.Built.read(Data(BuiltCardsFixture.askJSON().replacingOccurrences(of: "built_cards", with: "cards").utf8)) == nil, "another step")
        try expect(SetupApproval.builtCardsRequest(cards) == nil, "no request")
    }),
    Test("only KIFF's draft route, POST, is signed", awaiting: {
        let served = try await ask()
        try expect(SetupApproval.builtCardsRequest(served) != nil, "KIFF's draft route")
        for (method, path) in [("GET", "/v1/me/agent-drafts"), ("PUT", "/v1/me/agent-drafts"), ("POST", "/v1/me/agent-drafts/d1/confirm"),
                               ("POST", "/v1/me/agent-drafts/preview"), ("POST", "/v1/me/mandates"), ("POST", "https://evil.example/v1/me/agent-drafts"),
                               ("POST", "/v1/me/agent-drafts?x=1")] {
            let read = try await ask(BuiltCardsFixture.askJSON(method: method, path: path))
            try expect(SetupApproval.builtCardsRequest(read) == nil, "\(method) \(path)")
        }
        // The key's act is that route, with exactly the bytes given, named by tafs cloud's reason.
        let bytes = try BuiltCardsFixture.signed()
        let act = KeyAct.submitBuiltCards(body: bytes)
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/me/agent-drafts")
        try expectEqual(act.body, bytes)
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(act.title(words, device: "Give Refunds its Cards"), "Give Refunds its Cards")
        try expect(Ask.of(act) == nil, "never asked of the phone from here")
    }),
    Test("the bytes are held to KIFF's own preview: its title and lines drawn as KIFF wrote them, anything else refused") {
        let bytes = try BuiltCardsFixture.signed()
        let preview = Data(BuiltCardsFixture.kiffPreview().utf8)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: preview, agent: "refunds-acme"),
                        .sign(title: "Refunds Cards", lines: [["Refunds up to 40.50 EUR each"]]))
        let notThis = SetupApproval.BuiltCardsCheck.refused(why: "approval.device_can_not_approve_approve")
        let missing = SetupApproval.BuiltCardsCheck.refused(why: "approval.card_words_missing")
        // Not this card's: no agent read, another agent, a preview that failed, bytes that aren't canonical, a digest KIFF didn't give.
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: preview, agent: nil), notThis)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: preview, agent: ""), notThis)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: preview, agent: "other"), notThis)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: nil, agent: "refunds-acme"), notThis)
        try expectEqual(SetupApproval.builtCardsCheck(Data(BuiltCardsFixture.body().utf8), preview: preview, agent: "refunds-acme"), notThis)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: Data(BuiltCardsFixture.kiffPreview(digest: "od_2").utf8), agent: "refunds-acme"), notThis)
        let noSubject = try BuiltCardsFixture.signed(BuiltCardsFixture.body(subject: nil))
        try expectEqual(SetupApproval.builtCardsCheck(noSubject, preview: preview, agent: "refunds-acme"), notThis)
        // KIFF's words missing: a Card unworded, a title missing or left blank, lines left blank.
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: Data(BuiltCardsFixture.kiffPreview(lines: #"[" "]"#).utf8), agent: "refunds-acme"), missing)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: Data(BuiltCardsFixture.kiffPreview(title: nil).utf8), agent: "refunds-acme"), missing)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: Data(BuiltCardsFixture.kiffPreview(title: #"\u202e "#).utf8), agent: "refunds-acme"), missing)
        try expectEqual(SetupApproval.builtCardsCheck(bytes, preview: Data(BuiltCardsFixture.kiffPreview(lines: #"["\u202e"]"#).utf8), agent: "refunds-acme"), missing)
    },
    Test("KIFF's preview is read with the session, unsigned, over exactly the bytes; the draft goes with the key's assertion alone", awaiting: {
        let kiff = CannedTransport([(200, BuiltCardsFixture.kiffPreview()), (201, #"{"id":"dr_new","status":"confirmed"}"#), (403, #"{"error":"critical_key_required"}"#)])
        let client = AccountClient(transport: kiff, session: session, sign: { _ in "device" })
        let bytes = try BuiltCardsFixture.signed()
        _ = try await client.previewDraft(bytes)
        let made = try await client.submitBuiltCards(bytes, assertion: "assertion")
        try expectEqual(made, "dr_new")
        do {
            _ = try await client.submitBuiltCards(bytes, assertion: "assertion")
            throw Failure(description: "KIFF's refusal is thrown")
        } catch let refusal as KIFFError {
            try expectEqual(refusal, .refused(status: 403, code: "critical_key_required"))
        }
        let sent = kiff.sent
        try expectEqual(sent.map(\.method), ["POST", "POST", "POST"])
        try expectEqual(sent.map(\.path), ["/v1/me/agent-drafts/preview", "/v1/me/agent-drafts", "/v1/me/agent-drafts"])
        try expectEqual(sent.map(\.body), [bytes, bytes, bytes])
        try expect(sent[0].headers["KIFF-Device-Signature"] == nil && sent[0].headers["KIFF-Passkey-Assertion"] == nil, "the preview grants nothing")
        try expectEqual(sent[1].headers["KIFF-Passkey-Assertion"], "assertion")
        try expect(sent[1].headers["KIFF-Device-Signature"] == nil, "never the device key's")
    }),
]

/// Shown = signed, against the table every app reads (kiff/tafs `vectors/sign-check.json`, at the pin), as the iPhone's
/// `SignCheckVectorTests` and Android's `SignCheckVectorTest`: each row's exact draft bytes, KIFF's answer to this Mac's own
/// preview of them (null: it failed), the step's agent, and the draft its card shows with the version it showed (`card_draft`,
/// `card_version`, where a row has them), and what `SignCheck.draft` must say. Until the pin carries the
/// table, these pass with nothing to read; from the pin that has it, every row is read.
let coachSignCheckVectorTests: [Test] = [
    Test("vectors/sign-check.json: every row is answered as the table says, and every refusal is in it") {
        let url = URL(fileURLWithPath: ".shared/vectors/sign-check.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any]
        try expectEqual(Set(vector?.keys.map { $0 } ?? []), Set(["about", "rows"]))
        let rows = vector?["rows"] as? [[String: Any]] ?? []
        try expect(rows.count >= 30, "the table has its rows: \(rows.count)")
        for row in rows {
            let name = row["name"] as? String ?? "?"
            guard let draft = row["draft"] as? String, let agent = row["agent"] as? String, let want = row["out"] as? [String: Any] else {
                throw Failure(description: "\(name): a row this reader can't read")
            }
            // The draft is the exact bytes to sign; KIFF's preview is read as JSON, so any writing of it is the same answer.
            let preview: Data? = try (row["preview"] as? [String: Any]).map { try JSONSerialization.data(withJSONObject: $0) }
            let got = SignCheck.draft(Data(draft.utf8), preview: preview,
                                      expected: .init(agent: agent, draft: row["card_draft"] as? String, version: row["card_version"] as? String))
            if let lines = want["sign"] as? [[String]] {
                try expect(got == .sign(lines: lines), "\(name): \(got)")
            } else if let why = want["refuse"] as? String {
                try expect(got == .refuse(why: why), "\(name): \(got)")
            } else {
                throw Failure(description: "\(name): an out this reader can't read")
            }
        }
        let said = Set(rows.compactMap { ($0["out"] as? [String: Any])?["refuse"] as? String })
        try expectEqual(said, Set(["canonical", "preview", "keys", "agent", "replaces", "digest", "unworded"]))
        try expect(rows.contains { ($0["out"] as? [String: Any])?["sign"] != nil }, "it signs too")
    },
    Test("a Setup step's Card whose preview lines all draw nothing is unworded, and never signed; one inside a line keeps it") {
        func must<T>(_ value: T?, _ what: String) throws -> T {
            guard let value else { throw Failure(description: "the table has no \(what)") }
            return value
        }
        let url = URL(fileURLWithPath: ".shared/vectors/sign-check.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let rows = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["rows"] as? [[String: Any]] ?? []
        let signs = try must(rows.first { ($0["out"] as? [String: Any])?["sign"] != nil }, "a row that signs")
        let draft = try must(signs["draft"] as? String, "its draft")
        let agent = try must(signs["agent"] as? String, "its agent")
        var preview = try must(signs["preview"] as? [String: Any], "its preview")
        let cards = try must(preview["cards"] as? [[String: Any]], "its cards")
        func check(_ lines: [String]) throws -> SignCheck.Out {
            preview["cards"] = cards.map { card -> [String: Any] in var c = card; c["lines"] = lines; return c }
            return SignCheck.draft(Data(draft.utf8), preview: try JSONSerialization.data(withJSONObject: preview), expected: .init(agent: agent))
        }
        try expect(try check(["\u{200B}"]) == .refuse(why: "unworded"), "a zero-width space alone")
        try expect(try check(["\u{2060}\u{FEFF}", " \u{00AD}\u{200E}"]) == .refuse(why: "unworded"), "only hidden characters, spaces and a direction mark")
        let inside = "Refund a pay\u{200B}ment: up to €100.00 each"
        try expect(try check([inside, "\u{200B}"]) == .sign(lines: Array(repeating: [inside], count: cards.count)), "one inside a line keeps it; the empty one goes")
    },
    Test("a built draft that replaces is signed only when it names the card's own draft at the version it showed") {
        func must<T>(_ value: T?, _ what: String) throws -> T {
            guard let value else { throw Failure(description: "the table has no \(what)") }
            return value
        }
        let url = URL(fileURLWithPath: ".shared/vectors/sign-check.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        let rows = (try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])?["rows"] as? [[String: Any]] ?? []
        let signs = try must(rows.first { ($0["out"] as? [String: Any])?["sign"] != nil }, "a row that signs")
        let draft = try must(signs["draft"] as? String, "its draft")
        let agent = try must(signs["agent"] as? String, "its agent")
        let preview = try JSONSerialization.data(withJSONObject: try must(signs["preview"] as? [String: Any], "its preview"))
        let lines = try must((signs["out"] as? [String: Any])?["sign"] as? [[String]], "its lines")
        try expect(draft.hasSuffix("}") && !draft.contains("\"replaces\""), "a draft to add replaces to")
        // `replaces` sorts after every other key of a draft, so the body stays its own canonical JSON.
        func check(_ replaces: String, card: String? = "drf_coach", version: String? = "v3") -> SignCheck.Out {
            let body = String(draft.dropLast()) + ",\"replaces\":" + replaces + "}"
            return SignCheck.draft(Data(body.utf8), preview: preview, expected: .init(agent: agent, draft: card, version: version))
        }
        let mine = #"{"draft":"drf_coach","version":"v3"}"#
        try expect(check(mine) == .sign(lines: lines), "the card's own draft, at the version it showed")
        try expect(check(#"{"draft":"drf_other","version":"v3"}"#) == .refuse(why: "replaces"), "another draft")
        try expect(check(#"{"draft":"drf_coach","version":"v2"}"#) == .refuse(why: "replaces"), "another version")
        try expect(check(#"{"agent":"x","draft":"drf_coach","version":"v3"}"#) == .refuse(why: "replaces"), "a key besides the two")
        try expect(check(#"{"draft":"drf_coach","version":3}"#) == .refuse(why: "replaces"), "a version that isn't a string")
        try expect(check(#"["drf_coach","v3"]"#) == .refuse(why: "replaces"), "not an object")
        try expect(check(#"{"draft":"","version":""}"#, card: "", version: "") == .refuse(why: "replaces"), "blank on both sides")
        try expect(check(mine, card: nil, version: nil) == .refuse(why: "replaces"), "where the step shows no draft")
        try expect(check(mine, version: nil) == .refuse(why: "replaces"), "where the card's version is unknown")
    },
]
