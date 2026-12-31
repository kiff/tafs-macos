import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_mac", approvalMode: "phone")
private let request = #"{"server":"mcp.stripe.example","agent":"refunds","tools":[]}"#

/// planque's grant read alone, marked fresh, with its digest over its request and the list a new sign-in brings back.
private func fresh(_ moves: String) throws -> String {
    let digest = Encoding.hex(testSHA256(try JCS.canonical(try JCS.parse(Data(request.utf8)))))
    return #"{"id":"g1","status":"needs_reconnect","vendor":"Stripe","reconnect":"fresh","digest":"\#(digest)","request":\#(request),"fresh_moves":\#(moves)}"#
}

private let two = #"[{"id":"g1","taf":"Refunds"},{"id":"g2","taf":"Invoices"}]"#
private let three = #"[{"id":"g1","taf":"Refunds"},{"id":"g2","taf":"Invoices"},{"id":"g3","taf":"Quotes"}]"#
/// KIFF's ask, open until long after the test.
private let taken = #"{"id":"ask_1","status":"open","expires_at":"2099-01-01T00:00:00Z","phone_name":"Pixel"}"#
private func read(_ status: String) -> String { #"{"id":"ask_1","status":"\#(status)","expires_at":"2099-01-01T00:00:00Z"}"# }

@MainActor
private func make(planque: [(Int, String)], kiff: [(Int, String)], account withAccount: Bool = true) -> (ConnectAppsModel, CannedTransport, CannedTransport) {
    let reads = CannedTransport(planque)
    let source = ConnectionsSource(transport: reads, tenant: "t1", proof: { "t=1700000000000,v1=c2ln,d=dev_mac" })
    let asks = CannedTransport(kiff)
    var account = AccountClient(transport: asks, session: session)
    account.sign = { _ in "t=x,v1=sig" }
    let model = ConnectAppsModel(cloud: CloudClient(transport: CannedTransport([(200, #"{"apps":[]}"#)]), session: session), connections: source,
                                 touchID: TouchIDOnly(available: { false }, confirm: { _, _ in }),
                                 account: withAccount ? account : nil, sha256: testSHA256)
    return (model, reads, asks)
}

/// The ask KIFF was sent, as the phone reads it: its request's `url` and `body`.
private func wire(_ sent: HTTPRequest?) throws -> [String: String] {
    guard let sent, let object = try JSONSerialization.jsonObject(with: sent.body) as? [String: Any],
          let request = object["request"] as? [String: Any] ?? (object as [String: Any]?) else { throw KIFFError.unreadable }
    return request.compactMapValues { $0 as? String }
}

let freshSignInMacTests: [Test] = [
    Test("Sign in again on a connection planque marks fresh reads it alone, shows what it brings back, and asks the phone for planque's new sign-in over that list", awaiting: { @MainActor in
        let (model, reads, asks) = make(planque: [(200, try fresh(two)), (200, try fresh(two))], kiff: [(201, taken), (200, read("done"))])
        try expect(model.asksFresh, "a session, its signed reads and SHA-256")
        await model.readFresh("g1")
        guard case .ready(let ready)? = model.freshReads["g1"] else { throw Failure(description: "the list wasn't read") }
        try expectEqual(ready.others, [FreshMove(id: "g2", taf: "Invoices")])
        try expectEqual(reads.sent.map { $0.method + " " + $0.path }, ["GET /v1/accounts/t1/grants/g1"])
        try expect(asks.sent.isEmpty, "nothing asked before the person reads the list")
        await model.askPhoneFresh("g1")
        // Read again before the ask; the ask is planque's new sign-in, over the list shown, by its hash.
        try expectEqual(reads.sent.filter { $0.path == "/v1/accounts/t1/grants/g1" }.count, 2)
        try expectEqual(asks.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/asks", "GET /v1/me/asks/ask_1"])
        try expectEqual(asks.sent.first?.body, ready.ask.body)
        let moves = [FreshMove(id: "g1", taf: "Refunds"), FreshMove(id: "g2", taf: "Invoices")]
        let shown = String(decoding: ready.ask.body, as: UTF8.self)
        try expect(shown.contains("/v1/accounts/t1/grants/g1/connect-fresh"), "planque's new sign-in")
        try expect(shown.contains(FreshMoves.sha256(moves, sha256: testSHA256)), "over the list shown")
        // Signed on the phone: the list closes, and the connections are read again.
        try expect(model.freshReads["g1"] == nil, "closed once signed")
    }),
    Test("a list that changed since it was shown is shown again, and nothing is asked over the one read before", awaiting: { @MainActor in
        let (model, _, asks) = make(planque: [(200, try fresh(two)), (200, try fresh(three))], kiff: [(201, taken)])
        await model.readFresh("g1")
        await model.askPhoneFresh("g1")
        try expect(asks.sent.isEmpty, "the phone isn't asked")
        guard case .ready(let now)? = model.freshReads["g1"] else { throw Failure(description: "the new list isn't shown") }
        try expectEqual(now.others.map(\.taf), ["Invoices", "Quotes"])
    }),
    Test("a list not read whole, or a grant that couldn't be read, says so and asks nothing; with no session nothing is read", awaiting: { @MainActor in
        let holed = #"[{"id":"g1","taf":"Refunds"},{"taf":"no id"}]"#
        let (model, _, asks) = make(planque: [(200, try fresh(holed))], kiff: [(201, taken)])
        await model.readFresh("g1")
        try expectEqual(model.freshReads["g1"], .unread)
        await model.askPhoneFresh("g1")
        try expect(asks.sent.isEmpty, "the phone isn't asked")
        let (refused, _, _) = make(planque: [(404, #"{"error":"not_found"}"#)], kiff: [])
        await refused.readFresh("g1")
        try expectEqual(refused.freshReads["g1"], .unread)
        let (none, reads, _) = make(planque: [(200, try fresh(two))], kiff: [], account: false)
        try expect(!none.asksFresh, "no session to ask with")
        await none.readFresh("g1")
        try expect(reads.sent.isEmpty && none.freshReads["g1"] == nil, "nothing read")
    }),
    Test("Not now closes the list, and the phone isn't asked", awaiting: { @MainActor in
        let (model, _, asks) = make(planque: [(200, try fresh(two))], kiff: [(201, taken)])
        await model.readFresh("g1")
        model.closeFresh("g1")
        try expect(model.freshReads["g1"] == nil, "closed")
        await model.askPhoneFresh("g1")
        try expect(asks.sent.isEmpty, "nothing asked once closed")
    }),
]
