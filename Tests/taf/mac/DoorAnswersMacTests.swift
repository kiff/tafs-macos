import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

@MainActor
private func model(_ answers: [(Int, String)]) async -> (DoorsModel, CannedTransport) {
    let transport = CannedTransport([(200, #"{"doors":[\#(answersDoorJSON())],"apps":[],"knocks":[]}"#)] + answers)
    let model = DoorsModel(cloud: CloudClient(transport: transport, session: session), taf: "taf-1")
    model.retryDelays = [0, 0]
    await model.load()
    return (model, transport)
}

let tafDoorAnswersMacTests: [Test] = [
    Test("on is signed on the key over exactly the PATCH, under tafs cloud's prompt; off is a click with the session", awaiting: { @MainActor in
        let (model, transport) = await model([(200, #"{"door":\#(answersDoorJSON(proven: true))}"#), (200, #"{"door":\#(answersDoorJSON(proven: false))}"#)])
        var signed: [(KeyAct, String)] = []
        model.signWithKey = { act, title in signed.append((act, title)); return "assertion" }
        let off = try AccountClient.decoder.decode(TafDoors.Door.self, from: Data(answersDoorJSON().utf8))
        await model.setAnswers(off, replies: false, on: true, prompt: "Let this taf answer anyone whose address is proven")
        try expectEqual(signed.count, 1)
        try expectEqual(signed.first?.0, .doorAnswers(taf: "taf-1", door: "door_e", body: Data(#"{"proven_senders":true}"#.utf8)))
        try expectEqual(signed.first?.1, "Let this taf answer anyone whose address is proven")
        try expectEqual(model.doors.first?.provenSenders, true, "the switch shows tafs cloud's answer")
        await model.setAnswers(off, replies: false, on: false, prompt: "x")
        try expectEqual(signed.count, 1, "off is never signed")
        let last = transport.sent.last
        try expectEqual(last?.method, "PATCH")
        try expectEqual(String(decoding: last?.body ?? Data(), as: UTF8.self), #"{"proven_senders":false}"#)
        try expectEqual(model.doors.first?.provenSenders, false)
    }),
    Test("a Mac without a key never shows it on while nothing was sent; a refusal or a closed sheet leaves it as tafs cloud last answered", awaiting: { @MainActor in
        let (keyless, transport) = await model([])
        let off = keyless.doors[0]
        let before = transport.sent.count
        await keyless.setAnswers(off, replies: true, on: true, prompt: "x")
        try expectEqual(transport.sent.count, before, "nothing sent without a key")
        try expectEqual(keyless.doors.first?.replies, "ask")
        try expect(keyless.error != nil, "it says to approve on another device")

        let (refused, _) = await model([(403, #"{"error":"not allowed","words":"Only the taf's managers can change this."}"#)])
        refused.signWithKey = { _, _ in "assertion" }
        await refused.setAnswers(refused.doors[0], replies: true, on: true, prompt: "x")
        try expectEqual(refused.doors.first?.replies, "ask")
        try expect(refused.error != nil, "the refusal is said")

        let (closed, sent) = await model([])
        closed.signWithKey = { _, _ in throw CancellationError() }
        let count = sent.sent.count
        await closed.setAnswers(closed.doors[0], replies: false, on: true, prompt: "x")
        try expectEqual(sent.sent.count, count, "a closed sheet sends nothing")
        try expectEqual(closed.doors.first?.provenSenders, false)
    }),
]
