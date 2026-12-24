import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_mac", approvalMode: "phone")

/// A chat waiting on the taf's Card: its app is connected, and KIFF's draft names the Card.
private let cardThread = #"""
{"working":false,"items":[
  {"type":"card","card":{"key":"s1#a1","session":"s1","at":"2026-12-23T09:00:00Z","component":{"id":"a1","type":"approval","title":"Refunds","grant":"g1","draft":"d1","waits":"owner","connection":{"done":true,"words":"Stripe is connected"}}}}
]}
"""#

private let connected = #"[{"id":"g1","status":"connected","vendor":"Stripe","request":{"server":"mcp.stripe.example","agent":"refunds","tools":[]}}]"#

private func draft(_ status: String = "draft") -> String {
    #"{"id":"d1","agent_id":"refunds","status":"\#(status)","version":"v3","cards":[{"lines":["Refund up to 50 EUR"],"grants":[{"action":"refund"}]}]}"#
}

private func sign(version: String = "v3") -> String {
    #"{"outcome":"sign","ask":{"id":"ask_2","step":"cards","message":"tafs.cards.v1|t1|d1|\#(version)","reason":"r","kiff":{"draft":"d1","version":"\#(version)"}}}"#
}

private let answered = #"{"outcome":"answered","note":"Approved"}"#
/// KIFF's ask, open until long after the test.
private let taken = #"{"id":"ask_1","status":"open","expires_at":"2099-01-01T00:00:00Z","phone_name":"Pixel"}"#
private func read(_ status: String) -> String { #"{"id":"ask_1","status":"\#(status)","expires_at":"2099-01-01T00:00:00Z"}"# }

@MainActor
private func make(_ cloudAnswers: [(Int, String)], kiff: [(Int, String)], draftStatus: String = "draft")
    async throws -> (CoachModel, Thread.Card, CannedTransport, CannedTransport, AccountClient) {
    let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(connected.utf8))
    let read = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(draft(draftStatus).utf8))
    let transport = CannedTransport([(200, setupAnswer), (200, noChats), (200, cardThread)] + cloudAnswers)
    let model = CoachModel(cloud: CloudClient(transport: transport, session: session), sleep: { _ in },
                           grants: { grants }, drafts: { _ in read })
    await model.load()
    await model.readNamed()
    guard case .loaded(_, let page) = model.state, let card = page.cards.first(where: { $0.key == "s1#a1" }) else {
        throw KIFFError.unreadable
    }
    let asks = CannedTransport(kiff)
    var account = AccountClient(transport: asks, session: session)
    account.sign = { _ in "t=x,v1=sig" }
    return (model, card, transport, asks, account)
}

/// The cloud's requests after the chat was read: the taps on Approve.
private func taps(_ transport: CannedTransport) -> [String] {
    transport.sent.dropFirst(3).filter { $0.method == "POST" }.map { $0.path + " " + String(decoding: $0.body, as: UTF8.self) }
}

private let tapped = #"/v1/tafs/taf-coach/components/a1/approval {"draft":"d1","grant":"g1","session":"s1","shown_draft":"v3"}"#

/// One button for every card a computer can't approve: the taf's own Card, on a Mac that can't sign it, is confirmed on the
/// phone (tafs-windows' `PhoneCardTests`).
/// Coach's chat waiting on the taf's Card, with planque's list as each read finds it: the last answer stands for any more.
@MainActor
private func late(_ lists: [String]) async throws -> (CoachModel, Thread.Card) {
    let read = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(draft().utf8))
    let answers = try lists.map { try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data($0.utf8)) }
    let reads = Reads()
    let threads: [(Int, String)] = Array(repeating: (200, cardThread), count: 4)
    let model = CoachModel(cloud: CloudClient(transport: CannedTransport([(200, setupAnswer), (200, noChats)] + threads), session: session),
                           sleep: { _ in }, grants: { reads.count += 1; return answers[min(reads.count, answers.count) - 1] }, drafts: { _ in read })
    await model.load()
    await model.readNamed()
    guard case .loaded(_, let page) = model.state, let card = page.cards.first(where: { $0.key == "s1#a1" }) else {
        throw Failure(description: "no card read")
    }
    return (model, card)
}

private final class Reads: @unchecked Sendable { var count = 0 }

let coachCardAskMacTests: [Test] = [
    Test("a card whose draft is read and whose connection isn't listed is being read, and Try again brings the connection", awaiting: { @MainActor in
        let (model, card) = try await late(["[]", connected])
        try expect(!model.cardPhoneAskable(card), "its connection isn't listed, so the phone isn't asked")
        try expectEqual(model.cardRead(card), .unread)
        await model.readAgain(card)
        try expectEqual(model.cardRead(card), .read)
        try expect(model.cardPhoneAskable(card), "and now it is")
    }),
    Test("a card's connection read late changes what the chat measures itself again for, as its Approve comes", awaiting: { @MainActor in
        let (model, card) = try await late(["[]", connected])
        let before = CoachView.cardsShape(model)
        await model.readAgain(card)
        // On macOS 12 the chat kept the height it measured before the card grew; a change here measures it again.
        try expect(CoachView.cardsShape(model) != before, "planque's grant, read late, changes the chat's shape")
        try expect(model.cardPhoneAskable(card), "and the card now has its Approve")
    }),
    Test("tafs cloud's mark, come with the thread, changes what the chat measures itself again for, as the card's Approve comes", awaiting: { @MainActor in
        // A phone line's card: no app, its draft's Cards in KIFF's lines, and at first no mark of tafs cloud's (`awaitsMark`).
        func thread(marked: Bool) -> String {
            let mark = marked ? #","signs":{"card":true},"draft_version":"v3""# : ""
            return #"{"working":false,"items":[{"type":"card","card":{"key":"s1#a1","session":"s1","at":"2026-12-23T09:00:00Z","component":{"id":"a1","type":"approval","title":"Phone line","draft":"d1","waits":"owner""# + mark + "}}}]}"
        }
        let line = #"{"id":"d1","agent_id":"desk","status":"draft","version":"v3","cards":[{"id":"c1","grants":[{"action":"phone_number_claim"}],"lines":["A number"]}],"category_lines":[{"group":"goes_ahead","category":"limit","words":"A number"}]}"#
        let read = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(line.utf8))
        let threads: [(Int, String)] = [(200, thread(marked: false))] + Array(repeating: (200, thread(marked: true)), count: 3)
        let model = CoachModel(cloud: CloudClient(transport: CannedTransport([(200, setupAnswer), (200, noChats)] + threads), session: session),
                               sleep: { _ in }, grants: { [] }, drafts: { _ in read })
        await model.load()
        await model.readNamed()
        guard case .loaded(_, let page) = model.state, let card = page.cards.first(where: { $0.key == "s1#a1" }) else {
            throw Failure(description: "no card read")
        }
        try expectEqual(model.cardRead(card), .unread)
        let before = CoachView.cardsShape(model)
        await model.readAgain(card)
        // The grant and the draft are as they were; only the thread brought the mark.
        try expect(CoachView.cardsShape(model) != before, "the mark, read late, changes the chat's shape")
        guard case .loaded(_, let after) = model.state, let marked = after.cards.first(where: { $0.key == "s1#a1" }) else {
            throw Failure(description: "no card read again")
        }
        try expect(model.cardPhoneAskable(marked), "and the card now has its Approve")
    }),
    Test("a draft whose Cards weren't read is no draft read: the card is being read, as Windows' DraftUnread", awaiting: { @MainActor in
        var fields = try JSONSerialization.jsonObject(with: Data(draft().utf8)) as? [String: Any] ?? [:]
        fields["cards"] = nil
        let read = try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: fields))
        try expect(read.cards == nil, "the draft holds no cards list")
        let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(connected.utf8))
        let threads: [(Int, String)] = [(200, cardThread)]
        let model = CoachModel(cloud: CloudClient(transport: CannedTransport([(200, setupAnswer), (200, noChats)] + threads), session: session),
                               sleep: { _ in }, grants: { grants }, drafts: { _ in read })
        await model.load()
        await model.readNamed()
        guard case .loaded(_, let page) = model.state, let card = page.cards.first(where: { $0.key == "s1#a1" }) else {
            throw Failure(description: "no card read")
        }
        try expectEqual(model.cardRead(card), .unread)
        try expect(!model.cardPhoneAskable(card), "and the phone isn't asked over it")
    }),
    Test("a card's minute is forgotten once it reads, and starts anew when its chat is opened", awaiting: { @MainActor in
        let (model, card) = try await late(["[]", connected, "[]"])
        try expectEqual(model.cardRead(card), .unread)
        let first = model.readingSince(card)
        try expectEqual(model.readingSince(card), first)
        await model.readNamed()
        try expectEqual(model.cardRead(card), .read)
        await model.readNamed()
        try expectEqual(model.cardRead(card), .unread)
        let second = model.readingSince(card)
        try expect(second > first, "late again: a minute of its own")
        await model.open(chat: "s1")
        try expect(model.readingSince(card) > second, "the chat opened again: a new one")
    }),
    Test("the Card is signed on the phone, at the version drawn, and tafs cloud is told of the same tap again", awaiting: { @MainActor in
        let (model, card, transport, asks, account) = try await make([(200, sign()), (200, answered)], kiff: [(201, taken), (200, read("done"))])
        try expect(!model.cardStepOffered(card), "this Mac has no key to sign it")
        try expect(model.cardPhoneAskable(card), "so the phone is asked")
        await model.approveCardOnPhone(card, account: account)
        try expectEqual(taps(transport).count, 2)
        try expectEqual(taps(transport).first, tapped)
        try expectEqual(taps(transport).last, tapped)
        try expectEqual(asks.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/asks", "GET /v1/me/asks/ask_1"])
        try expectEqual(asks.sent.first?.body, Ask.of(.confirmDraft(id: "d1", version: "v3"))?.body)
        try expect(model.notAnswered["s1#a1"] == nil, "tafs cloud answered")
    }),
    Test("not signed on the phone, nothing more is sent, and the ask's own line says so", awaiting: { @MainActor in
        let (model, card, transport, asks, account) = try await make([(200, sign())], kiff: [(201, taken), (200, read("declined"))])
        await model.approveCardOnPhone(card, account: account)
        try expectEqual(taps(transport), [tapped])
        try expectEqual(asks.sent.count, 2)
        try expectEqual(model.grantPhoneAsks["s1#a1"]?.shown, .declined)
    }),
    Test("a Card changed since it was shown is never asked", awaiting: { @MainActor in
        let (model, card, transport, asks, account) = try await make([(200, sign(version: "v4"))], kiff: [])
        await model.approveCardOnPhone(card, account: account)
        try expectEqual(taps(transport), [tapped])
        try expect(asks.sent.isEmpty, "the phone isn't asked")
        try expectEqual(model.notAnswered["s1#a1"], Words.app("approval.device_can_not_approve_approve"))
    }),
    Test("a Card signed already is told of, and never asked of the phone again", awaiting: { @MainActor in
        let (model, card, transport, asks, account) = try await make([(200, sign())], kiff: [], draftStatus: "confirmed")
        try expect(model.cardPhoneAskable(card), "its card still waits")
        await model.approveCardOnPhone(card, account: account)
        try expectEqual(taps(transport), [tapped])
        try expect(asks.sent.isEmpty, "the phone isn't asked")
    }),
    Test("no phone to ask: the card keeps KIFF's refusal, which adds this Mac with one", awaiting: { @MainActor in
        let (model, card, _, _, account) = try await make([(200, sign())], kiff: [(403, #"{"error":"no_phone_to_ask"}"#)])
        await model.approveCardOnPhone(card, account: account)
        try expectEqual(model.grantPhoneAsks["s1#a1"]?.refused.map(SignDoor.after), .addPhone)
    }),
    Test("a sign-out leaves no ask on any card", awaiting: { @MainActor in
        let (model, card, _, _, account) = try await make([(200, sign())], kiff: [(403, #"{"error":"no_phone_to_ask"}"#)])
        await model.approveCardOnPhone(card, account: account)
        try expect(!model.grantPhoneAsks.isEmpty, "the refusal is drawn")
        model.signedOut()
        try expect(model.grantPhoneAsks.isEmpty, "gone at sign-out")
    }),
]
