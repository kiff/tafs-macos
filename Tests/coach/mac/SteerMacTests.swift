import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let atWork = #"{"working":{"session":"s1","run":"run-7"},"items":[{"type":"message","message":{"id":"m1","from":"owner","kind":"message","text":"Find a blue chair","session":"s1"}}]}"#

let coachSteerMacTests: [Test] = [
    Test("written while the taf works, a message goes to the run at work, once, with hold; the thread then says where it is", awaiting: { @MainActor in
        let kept = #"{"working":{"session":"s1","run":"run-7"},"items":[],"steering":{"untaken":[{"text":"Under 200 euros","at":"t"}]}}"#
        let transport = CannedTransport([(200, atWork), (200, #"{"run":"run-7","status":"RUNNING"}"#), (200, kept)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Shop"), sleep: { _ in })
        model.followsRunsAtWork = false // steering is tested here; following, in ChatRefreshMacTests
        await model.load()
        try expectEqual(model.steerableRun, "run-7")
        model.draft = "Under 200 euros"
        try expect(model.canSend, "the box sends while the taf works")
        await model.send()
        let steer = transport.sent.first { $0.path == "/v1/tafs/taf-1/steer" }
        try expect(steer != nil, "it steered")
        let body = try JSONSerialization.jsonObject(with: steer?.body ?? Data()) as? [String: Any]
        try expectEqual(body?["hold"] as? Bool, true)
        try expectEqual(body?["text"] as? String, "Under 200 euros")
        try expect(!transport.sent.contains { $0.path.contains("/messages") }, "never also sent as a new message")
        try expectEqual(model.draft, "")
        guard case .loaded(_, let page) = model.state else { throw Failure(description: "the chat") }
        try expectEqual(page.steering?.untaken.map(\.text), ["Under 200 euros"])
    }),
    Test("a chat that holds all it can says tafs cloud's words, and the person's words go back in the box: nothing is sent again", awaiting: { @MainActor in
        let full = #"{"error":"Up to 10 messages, 2,000 characters in all, can wait for the taf. Send this once it's done.","code":"held_full"}"#
        let transport = CannedTransport([(200, atWork), (409, full)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Shop"), sleep: { _ in })
        model.followsRunsAtWork = false // steering is tested here; following, in ChatRefreshMacTests
        await model.load()
        model.draft = "One more thing"
        await model.send()
        try expectEqual(model.steerNotice, "Up to 10 messages, 2,000 characters in all, can wait for the taf. Send this once it's done.")
        try expectEqual(model.draft, "One more thing")
        try expect(transport.sent.filter { $0.path.hasSuffix("/steer") }.count == 1, "sent once")
    }),
    Test("words tried again after a failed send carry the same id, so tafs cloud takes them once; new words get a new one", awaiting: { @MainActor in
        let transport = CannedTransport([(200, atWork), (500, "{}"), (200, #"{"run":"run-7","status":"RUNNING"}"#), (200, atWork),
                                         (200, #"{"run":"run-7","status":"RUNNING"}"#), (200, atWork)])
        let model = CoachModel(cloud: CloudClient(transport: transport, session: session), taf: Coach(id: "taf-1", name: "Shop"), sleep: { _ in })
        model.followsRunsAtWork = false // steering is tested here; following, in ChatRefreshMacTests
        await model.load()
        model.draft = "Under 200 euros"
        await model.send()
        try expectEqual(model.draft, "Under 200 euros")
        await model.send()
        model.draft = "And in blue"
        await model.send()
        let ids = transport.sent.filter { $0.path.hasSuffix("/steer") }.map {
            (try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any])?["client_message_id"] as? String
        }
        try expect(ids.count == 3 && ids.allSatisfy { $0 != nil }, "every steer carries an id")
        try expect(ids[0] == ids[1], "the same words tried again keep their id")
        try expect(ids[2] != ids[0], "new words, a new id")
    }),
]
