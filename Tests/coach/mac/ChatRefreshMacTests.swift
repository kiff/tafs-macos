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
]
