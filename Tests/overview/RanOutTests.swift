import Foundation

/// Home's questions that ran out (`ran_out`), as the iPhone reads them: each row on its own, each once, and the two calls a card makes.
private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let row = #"{"id":"exc_1","taf":{"id":"taf-1","name":"Rae"},"title":"Refund a payment","amount":"€120.00","about":"Order 1042","asked":"2026-10-28T08:00:00.000Z","ran_out":"2026-10-29T08:00:00.000Z","nothing":"paid"}"#

private func page(_ field: String) throws -> Home.Page {
    try AccountClient.decoder.decode(Home.Page.self, from: Data((#"{"tafs":[]"# + field + "}").utf8))
}

let ranOutTests: [Test] = [
    Test("Home's questions that ran out: a row that doesn't read is left out and not the list, one id once, a word this app doesn't know is Nothing was done") {
        let blank = #"{"id":"exc_2","taf":{"id":"taf-1","name":"Rae"},"title":"  ","asked":"2026-10-28T08:00:00Z","ran_out":"2026-10-29T08:00:00Z","nothing":"done"}"#
        let noTaf = #"{"id":"exc_3","title":"Create an event","asked":"2026-10-28T08:00:00Z","ran_out":"2026-10-29T08:00:00Z"}"#
        let unknown = #"{"id":"exc_4","taf":{"id":"taf-1","name":"Rae"},"title":"Send the invoice","asked":"2026-10-28T08:00:00Z","ran_out":"2026-10-29T08:00:00Z","nothing":"sent"}"#
        let read = try page(",\"ran_out\":[\(row),\(blank),\(noTaf),\(row),\(unknown)]")
        try expectEqual(read.ranOut.map(\.id), ["exc_1", "exc_4"])
        try expectEqual(read.ranOut.map(\.nothingKey), ["needs_you.ran_out.nothing_paid", "needs_you.ran_out.nothing_done"])
        try expect(read.ranOut.last?.amount == nil && read.ranOut.last?.about == nil, "no sum and no word of the taf's: none drawn")
    },
    Test("Home's questions that ran out: none sent is none, unread is never none, and a list of another shape fails nothing") {
        try expect(try page("").ranOut.isEmpty && !(try page("").ranOutUnread), "not sent")
        try expect(try page(#","ran_out":[],"ran_out_unread":true"#).ranOutUnread, "couldn't be read: said so")
        try expect(!(try page(#","ran_out_unread":"yes""#).ranOutUnread), "anything but true is false")
        try expect(try page(#","ran_out":{"id":"exc_1"}"#).ranOut.isEmpty, "a list of another shape: none, and Home still reads")
        try expectEqual(Home.path, "/v1/home?can=reconnect,ran_out")
    },
    Test("Do it now and Leave it: tafs cloud's two routes, each with an empty body; Do it now hands back the chat it started", awaiting: {
        let transport = CannedTransport([(200, #"{"session":"s-9","run":"r-1"}"#), (200, #"{"left":true}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let again = try await cloud.ranOutAgain(taf: "taf-1", id: "exc_1")
        try expectEqual(again.session, "s-9")
        try await cloud.ranOutLeave(taf: "taf-1", id: "exc 2")
        try expectEqual(transport.sent.map { "\($0.method) \($0.path)" },
                        ["POST /v1/tafs/taf-1/holds/exc_1/again", "POST /v1/tafs/taf-1/holds/exc%202/leave"])
        try expectEqual(transport.sent.map { String(decoding: $0.body, as: UTF8.self) }, ["{}", "{}"])
    }),
    Test("Do it now that tafs cloud refuses (409, over elsewhere or a week old) throws, so the card stays and says why", awaiting: {
        let cloud = CloudClient(transport: CannedTransport([(409, #"{"error":"ran_out_over","words":"This was already done."}"#)]), session: session)
        var threw = false
        do { _ = try await cloud.ranOutAgain(taf: "taf-1", id: "exc_1") } catch { threw = true }
        try expect(threw, "refused: never read as done")
    }),
]
