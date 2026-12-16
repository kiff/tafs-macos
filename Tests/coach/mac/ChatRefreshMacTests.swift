import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let coachRefreshMacTests: [Test] = [
    Test("an open chat is read again when the person comes back to the Mac: what the phone did shows; nothing is read before it loads", awaiting: { @MainActor in
        let before = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"owner","kind":"message","text":"Refund Ben","session":"s1"}}]}"#
        let after = #"{"working":false,"items":[{"type":"message","message":{"id":"m1","from":"owner","kind":"message","text":"Refund Ben","session":"s1"}},{"type":"message","message":{"id":"m2","from":"taf","text":"Done on the phone"}}]}"#
        let transport = CannedTransport([(200, before), (200, after)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Refunds"), sleep: { _ in })
        let quiet = CannedTransport([])
        let unloaded = CoachModel(cloud: CloudClient(transport: quiet, session: session), taf: Coach(id: "taf-2", name: "Other"), sleep: { _ in })
        await unloaded.readAgainIfIdle()
        try expect(quiet.sent.isEmpty, "a chat not yet read is left to its own load: nothing is read")
        await model.load()
        guard case .loaded(_, let first) = model.state else { throw Failure(description: "the chat") }
        try expectEqual(first.items.count, 1)
        await model.readAgainIfIdle()
        guard case .loaded(_, let second) = model.state else { throw Failure(description: "the chat again") }
        try expect(second.items.count == 2, "the phone's answer shows")
        try expect(transport.sent.count == 2, "one read on coming back")
    }),
    Test("a new version being made is read again until tafs cloud says it is made; only reads, and never past the limit", awaiting: { @MainActor in
        let card = #"{"key":"s1:result-3","session":"s1",ANSWER"component":{"id":"result-3","type":"result","text":"New signatures","taf":{"agent":"agent_legal","name":"Legal desk","improves":"taf-legal"}}}"#
        let preparing = #"{"working":false,"items":[{"type":"card","card":"# + card.replacingOccurrences(of: "ANSWER", with: "") + "}]}"
        let made = #"{"working":false,"items":[{"type":"card","card":"# + card.replacingOccurrences(of: "ANSWER", with: #""answer":{"state":"answered","words":"Version 4","by":"tafs","outcome":{"version":4}},"#) + "}]}"
        let transport = CannedTransport([(200, preparing), (200, preparing), (200, made)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-legal", name: "Legal desk"), sleep: { _ in })
        await model.load()
        try expect(model.watchesVersion, "a version being made is watched")
        await model.watchVersion()
        try expect(!model.watchesVersion, "made: nothing is watched")
        guard case .loaded(_, let page) = model.state, case .card(let shown, _)? = page.items.first else { throw Failure(description: "the card") }
        try expect(shown.improvement == .made(4), "the card says the version made")
        try expect(transport.sent.count == 3, "read again until it was made, then no more")
        try expect(transport.sent.allSatisfy { $0.method == "GET" }, "watching only reads")
        // tafs cloud never answers: read at most the limit, then it stops.
        let still = CannedTransport(Array(repeating: (200, preparing), count: CoachModel.watchAtMost + 5))
        let waiting = CoachModel(cloud: CloudClient(transport: still, session: session), taf: Coach(id: "taf-legal", name: "Legal desk"), sleep: { _ in })
        await waiting.load()
        await waiting.watchVersion()
        try expect(still.sent.count == 1 + CoachModel.watchAtMost, "at most the limit")
    }),
]
