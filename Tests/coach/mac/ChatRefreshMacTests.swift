import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)


/// Holds the second read of the chat until the test lets it go, then answers it as the test says; every other read of the chat
/// is answered `chat`, by what each asks and not by turn. For a read that began before a newer one and ends after it.
private final class HeldRead: Transport, @unchecked Sendable {
    private let chat: String
    private var reads = 0
    private var waiting: CheckedContinuation<String, Never>?
    private(set) var holding = false
    init(chat: String) { self.chat = chat }

    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        guard request.method == "GET", request.path.contains("/conversation") else { return (404, Data("{}".utf8)) }
        reads += 1
        if reads == 2 {
            let body = await withCheckedContinuation { (go: CheckedContinuation<String, Never>) in
                waiting = go
                holding = true
            }
            return (200, Data(body.utf8))
        }
        return (200, Data(chat.utf8))
    }

    func letGo(_ body: String) {
        holding = false
        waiting?.resume(returning: body)
        waiting = nil
    }
}

let coachRefreshMacTests: [Test] = [
    Test("a read that finds a turn this Mac didn't start at work follows it to its answer, once; one with nothing at work reads no more", awaiting: { @MainActor in
        let asked = #"{"type":"message","message":{"id":"m1","from":"owner","kind":"message","text":"Make a click version","session":"s1"}}"#
        let quiet = #"{"working":false,"items":["# + asked + "]}"
        let working = #"{"working":{"session":"s1","run":"r9"},"items":["# + asked + "]}"
        let answered = #"{"working":false,"items":["# + asked + #",{"type":"message","message":{"id":"m2","from":"taf","text":"Version 2 can be tried"}}]}"#
        // Opened with nothing at work; a minute's look finds Coach at work on the yes it was told; that run is followed.
        let transport = CannedTransport([(200, quiet), (200, working), (200, working), (200, answered)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Refunds"), sleep: { _ in })
        await model.load()
        await model.readAgainIfIdle()
        for _ in 0..<200 {
            if case .loaded(_, let page) = model.state, page.items.count == 2 { break }
            await Task.yield()
        }
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "the chat") }
        try expect(page.items.count == 2, "the answer of a turn this Mac didn't start shows, with the chat left open")
        try expect(!page.working, "followed to its end")
        try expectEqual(transport.sent.count, 4)
        for _ in 0..<50 where model.pickingUp { await Task.yield() }
        try expect(!model.pickingUp, "the mark taken before the follow began is given back at its end, so a later turn is picked up too")
        // Nothing at work: the look reads once, and starts no follow.
        let still = CannedTransport([(200, quiet), (200, quiet)])
        let idle = CoachModel(cloud: CloudClient(transport: still, session: session), taf: Coach(id: "taf-1", name: "Refunds"), sleep: { _ in })
        await idle.load()
        await idle.readAgainIfIdle()
        for _ in 0..<50 { await Task.yield() }
        try expectEqual(still.sent.count, 2)
    }),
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
    // Every read of the chat goes through `readInOrder`, so each is drawn only if no newer one was: a retry and the stream's
    // fallback included. The one plain read left is the one `readInOrder` makes.
    Test("every read of the open chat is drawn in order: the one plain read is readInOrder's own, a retry's and the stream's fallback's among the ordered") {
        let view = try String(contentsOf: URL(fileURLWithPath: "Sources/App/coach/CoachView.swift"), encoding: .utf8)
        let plain = view.components(separatedBy: "await read(coach)").count - 1
        try expect(plain == 1 && view.contains("return (order, try await read(coach))"), "plain reads of the chat: \(plain)")
        try expect(view.components(separatedBy: "if newest(read.order) { show(coach, page) }").count - 1 >= 2, "a retry and the fallback draw only the newest")
    },
    Test("a read that began before a newer one and ends after it is never drawn over it: the chat stays as last read", awaiting: { @MainActor in
        let card = #"{"type":"message","message":{"id":"m1","from":"taf","text":"Friday call-back list needs your approval","session":"s1"}}"#
        let before = #"{"working":false,"items":["# + card + "]}"
        let after = #"{"working":false,"items":["# + card + #",{"type":"message","message":{"id":"m2","from":"owner","kind":"message","text":"Make it Thursday","session":"s1"}},{"type":"message","message":{"id":"m3","from":"taf","text":"Changed to Thursday","session":"s1"}}]}"#
        let transport = HeldRead(chat: after)
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Coach"), sleep: { _ in })
        await model.load()
        // A look begins and waits on a slow answer; meanwhile a newer read draws the chat with the message and its answer.
        let slow = Task { await model.readAgainIfIdle() }
        for _ in 0..<200 where !transport.holding { await Task.yield() }
        try expect(transport.holding, "the second read is held")
        await model.readAgainIfIdle()
        guard case .loaded(_, let drawn) = model.state else { throw Failure(description: "the chat") }
        try expectEqual(drawn.items.count, 3)
        // The slow one ends with the chat from before the message: it isn't drawn.
        transport.letGo(before)
        await slow.value
        guard case .loaded(_, let still) = model.state else { throw Failure(description: "the chat after") }
        try expect(still.items.count == 3, "the older read isn't drawn over the newer: the message and its answer stay")
    }),
]
