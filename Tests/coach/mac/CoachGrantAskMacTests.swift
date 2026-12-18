import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let digest = String(repeating: "a", count: 64)

/// A chat waiting on a Coach connection's approval: a pending planque grant, no Card made yet.
private func grantThread(draft: Bool = false) -> String {
    #"{"working":false,"items":[{"type":"card","card":{"key":"s1#a1","session":"s1","at":"2026-12-18T12:36:00Z","component":{"id":"a1","type":"approval","title":"Connect Stripe","grant":"grt_AbCdEfGhIjKlMnOp","waits":"owner"\#(draft ? #","draft":"d_1""# : "")}}}]}"#
}

private func grantJSON(profile: Bool = false, status: String = "pending") -> String {
    #"[{"id":"grt_AbCdEfGhIjKlMnOp","status":"\#(status)","vendor":"Stripe","digest":"\#(digest)","request":{"server":"https://mcp.stripe.com","agent":"refunds","tools":[]\#(profile ? #","profile":{"v":1}"# : "")}}]"#
}

@MainActor
private func make(matches: Bool = true, profile: Bool = false, draft: Bool = false, status: String = "pending") async throws -> (CoachModel, Thread.Card) {
    var grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(grantJSON(profile: profile, status: status).utf8))
    grants[0].digestMatches = matches
    if profile { grants[0].profile = .object(["v": .number("1")]) }
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, grantThread(draft: draft))])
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
]
