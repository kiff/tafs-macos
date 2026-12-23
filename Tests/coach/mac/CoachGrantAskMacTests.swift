import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let digest = String(repeating: "a", count: 64)

/// A chat waiting on a Coach connection's approval: a pending planque grant, no Card made yet.
private func grantThread(draft: Bool = false, type: String = "approval", answered: Bool = false, newer: Bool = false) -> String {
    let answer = answered ? #","answer":{"state":"answered","words":"Approve"}"# : ""
    let card = #"{"type":"card","card":{"key":"s1#a1","session":"s1","at":"2026-12-18T12:36:00Z"\#(answer),"component":{"id":"a1","type":"\#(type)","title":"Connect Stripe","grant":"grt_AbCdEfGhIjKlMnOp","waits":"owner"\#(draft ? #","draft":"d_1""# : "")}}}"#
    // A newer approval for the same connection, later in the chat: the first card is then history.
    let later = newer ? #",{"type":"card","card":{"key":"s1#a2","session":"s1","at":"2026-12-18T12:40:00Z","component":{"id":"a2","type":"approval","title":"Connect Stripe","grant":"grt_AbCdEfGhIjKlMnOp","waits":"owner"}}}"# : ""
    return #"{"working":false,"items":["# + card + later + "]}"
}

private func grantJSON(profile: Bool = false, status: String = "pending", ownChrome: Bool = false, signedIn: Bool = false, toolsChosen: Bool = false) -> String {
    let held = signedIn ? #","signed_in":true"# : ""
    // A held sign-in's request, with its tools chosen or none yet.
    let tools = toolsChosen ? #"{"tool":"stripe.refund","title":"Refund a charge"}"# : ""
    let chrome = ownChrome ? #","browser":{"driver":"extension","chrome":"chr_1","sites":["shop.example"]}"# : ""
    return #"[{"id":"grt_AbCdEfGhIjKlMnOp","status":"\#(status)"\#(held),"vendor":"Stripe","digest":"\#(digest)","request":{"server":"https://mcp.stripe.com","agent":"refunds","tools":[\#(tools)]\#(profile ? #","profile":{"v":1}"# : "")\#(chrome)}}]"#
}

@MainActor
private func make(matches: Bool = true, profile: Bool = false, draft: Bool = false, status: String = "pending", type: String = "approval",
                  answered: Bool = false, newer: Bool = false, ownChrome: Bool = false, signedIn: Bool = false, toolsChosen: Bool = false) async throws -> (CoachModel, Thread.Card) {
    var grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(grantJSON(profile: profile, status: status, ownChrome: ownChrome, signedIn: signedIn, toolsChosen: toolsChosen).utf8))
    grants[0].digestMatches = matches
    if profile { grants[0].profile = .object(["v": .number("1")]) }
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, grantThread(draft: draft, type: type, answered: answered, newer: newer))])
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in },
                           grants: { grants }, drafts: { _ in throw KIFFError.unreadable })
    await model.load()
    await model.readNamed()
    guard case .loaded(_, let page) = model.state, let card = page.cards.first(where: { $0.key == "s1#a1" }) else {
        throw KIFFError.unreadable
    }
    return (model, card)
}

/// 3.1, the owner's P1: on a Mac that can't sign, a Coach connection's approval asks the phone, which reads the grant itself
/// and signs planque's digest from its own read. The ask carries the approve body this card shows, hashes only.
let coachGrantAskMacTests: [Test] = [
    Test("a connection waiting for the person is asked of the phone with its digest alone, on this account's own grant", awaiting: { @MainActor in
        let (model, card) = try await make()
        let ask = model.grantPhoneAsk(card, tenant: "t1")
        let want = #"{"method":"POST","url":"https://planque.kiff.dev/v1/accounts/t1/grants/grt_AbCdEfGhIjKlMnOp/approve","body":"{\"digest\":\"\#(digest)\"}"}"#
        try expect(ask?.body == Data(want.utf8), "the ask's bytes")
    }),
    Test("a second taf on an app already signed in: planque's pending request holds the sign-in, and its approve is asked the same", awaiting: { @MainActor in
        let (model, card) = try await make(signedIn: true, toolsChosen: true)
        let ask = model.grantPhoneAsk(card, tenant: "t1")
        let want = #"{"method":"POST","url":"https://planque.kiff.dev/v1/accounts/t1/grants/grt_AbCdEfGhIjKlMnOp/approve","body":"{\"digest\":\"\#(digest)\"}"}"#
        try expect(ask?.body == Data(want.utf8), "the same approve, over the same digest")
        // Its tools not chosen yet: planque takes no approve, so nothing is asked.
        let (early, card2) = try await make(signedIn: true)
        try expect(early.grantPhoneAsk(card2, tenant: "t1") == nil, "a held sign-in with no tools chosen")
    }),
    Test("a grant with a profile is asked with the profile's own hash alone; KIFF's words are the phone's", awaiting: { @MainActor in
        let (model, card) = try await make(profile: true)
        let hash = try ProfileWords.digest(.object(["v": .number("1")]), sha256: PasskeyCrypto.sha256)
        let ask = model.grantPhoneAsk(card, tenant: "t1")
        let want = #"{"method":"POST","url":"https://planque.kiff.dev/v1/accounts/t1/grants/grt_AbCdEfGhIjKlMnOp/approve","body":"{\"digest\":\"\#(digest)\",\"kiff_profile\":{\"profile_sha256\":\"\#(hash)\"}}"}"#
        try expect(ask?.body == Data(want.utf8), "the ask's bytes, the profile's hash alone")
    }),
    Test("never asked: a digest that doesn't match, a card that also carries the taf's Card, or a request already answered", awaiting: { @MainActor in
        let (unmatched, card) = try await make(matches: false)
        try expect(unmatched.grantPhoneAsk(card, tenant: "t1") == nil, "a digest that doesn't match")
        let (carded, card3) = try await make(draft: true)
        try expect(carded.grantPhoneAsk(card3, tenant: "t1") == nil, "a card that also carries the taf's Card")
        // Only a request nobody answered: a connected, disconnected or failed grant is never asked.
        for status in ["connected", "disconnected", "failed"] {
            let (other, card4) = try await make(status: status)
            try expect(other.grantPhoneAsk(card4, tenant: "t1") == nil, "a \(status) grant")
        }
    }),
    Test("never asked: a card the person already answered, one a newer approval replaced, or one that isn't an approval", awaiting: { @MainActor in
        // Each fixture breaks one guard alone: without it, its row turns red.
        let (answered, card1) = try await make(answered: true)
        try expect(!card1.waitsForPerson, "the answered card no longer waits")
        try expect(answered.grantPhoneAsk(card1, tenant: "t1") == nil, "a card already answered")
        let (replaced, card2) = try await make(newer: true)
        try expect(replaced.replaced(card2), "a newer approval for the same connection")
        try expect(replaced.grantPhoneAsk(card2, tenant: "t1") == nil, "a card a newer approval replaced")
        guard case .loaded(_, let page) = replaced.state, let newest = page.cards.first(where: { $0.key == "s1#a2" }) else {
            throw Failure(description: "no newer card")
        }
        try expect(replaced.grantPhoneAsk(newest, tenant: "t1") != nil, "the newer approval is the one asked")
        // A sign-in card waiting on the person is asked as an approval is (the shared table's C16).
        let (signIn, card5) = try await make(type: "sign_in")
        try expect(signIn.grantPhoneAsk(card5, tenant: "t1") != nil, "a sign-in card waiting on the person")
        let (other, card3) = try await make(type: "notice")
        try expect(other.grantPhoneAsk(card3, tenant: "t1") == nil, "a card that isn't an approval")
    }),
    Test("never asked: a grant that uses the owner's own Chrome, as the phones: its approve carries their signature over its sites", awaiting: { @MainActor in
        let (model, card) = try await make(ownChrome: true)
        try expect(model.grant(for: card)?.usesOwnChrome == true, "read from the request's browser driver")
        try expect(model.grantPhoneAsk(card, tenant: "t1") == nil, "the owner's own Chrome is approved on the phone's own card")
    }),
]
