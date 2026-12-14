import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

/// A chat whose approval asks again for Setup's reads on a connection already made: no draft, the grant's re-ask.
private let reaskThread = #"""
{"working":false,"items":[
  {"type":"card","card":{"key":"s1#r1","session":"s1","at":"2026-12-14T09:01:00Z","component":{"id":"r1","type":"approval","title":"Read your wiki again","grant":"g1","waits":"owner","connection":{"done":true,"words":"Wiki is connected"},"signs":{"card":false}}}}
]}
"""#

@MainActor
private func make(_ preview: @escaping (String, AppConnections.Grant.SetupReadsAsk) async throws -> AccountClient.Draft) async throws -> (CoachModel, CannedTransport, Thread.Card) {
    let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(reaskGrant.utf8))
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, reaskThread)])
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in },
                           grants: { grants }, drafts: { _ in throw KIFFError.unreadable }, reaskPreviews: preview)
    // Everything the Card step needs is here, the key and the device's signature too, so a card with no draft is the one
    // reason Approve isn't offered.
    model.approveWithKey = { _, _ in Data() }
    model.signRequest = { _ in "sig" }
    await model.load()
    await model.readNamed()
    guard case .loaded(_, let page) = model.state,
          let card = page.items.compactMap({ if case .card(let card, _) = $0 { return card } else { return nil } }).first else {
        throw KIFFError.unreadable
    }
    return (model, transport, card)
}

private final class Asked: @unchecked Sendable { var grants: [String] = [] }

/// The Mac's re-ask, as Windows' way: Setup's read Card drawn by kind from KIFF's preview, with no Approve here; it's
/// approved on the phone or the iPad, with the approval key. Nothing is signed or sent from this Mac to approve it.
let coachReaskMacTests: [Test] = [
    Test("a re-ask's card is drawn from KIFF's preview at its digest, offers no Approve, and Approve sends nothing", awaiting: { @MainActor in
        let asked = Asked()
        let (model, transport, card) = try await make { grant, ask in
            asked.grants.append(grant)
            return try AccountClient.reaskDraft(grant: grant, digest: ask.digest, card: Data(reaskCard.utf8))
        }
        try expectEqual(model.reask(for: card)?.digest, "sha256:aa")
        try expect(model.reaskDraft(for: card) == nil, "not read yet")
        let grant = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(reaskGrant.utf8))[0]
        await model.loadReask(grant)
        await model.loadReask(grant)
        try expectEqual(asked.grants, ["g1"])
        try expectEqual(model.reaskDraft(for: card)?.id, "reask:g1")
        // No Approve on this Mac: the card step isn't offered, and asking for it sends nothing anywhere. The card is
        // connected with its Card next, so it's the missing draft that holds it: with one, the same card would be offered.
        try expect(card.connected && card.signs?.cardNext == true, "the Card step's other conditions hold")
        try expect(SetupApproval.offered(connected: card.connected, cardNext: card.signs?.cardNext == true, draft: "d1", shownDraft: "v1"),
                   "offered with a draft")
        try expect(!model.cardStepOffered(card), "no Approve here")
        let before = transport.sent.count
        await model.approveCard(card)
        try expectEqual(transport.sent.count, before)
        try expectEqual(transport.sent.filter { $0.method != "GET" }.map(\.path), [])
    }),
    Test("a preview read for another digest isn't drawn, and one that fails says why", awaiting: { @MainActor in
        let (model, _, card) = try await make { grant, _ in
            try AccountClient.reaskDraft(grant: grant, digest: "sha256:old", card: Data(reaskCard.utf8))
        }
        let grant = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(reaskGrant.utf8))[0]
        await model.loadReask(grant)
        try expect(model.reaskDraft(for: card) == nil, "another re-ask's Card")
        let (failing, _, failingCard) = try await make { _, _ in throw KIFFError.unreadable }
        await failing.loadReask(grant)
        try expect(failing.reaskDraft(for: failingCard) == nil, "not drawn")
        if case .failed? = failing.reaskDrafts["g1"] {} else { throw KIFFError.unreadable }
    }),
]
