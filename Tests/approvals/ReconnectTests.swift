import Foundation

private let one = #"{"kind":"reconnect","id":"connection:taf_1:Outlook","taf":{"id":"taf_1","name":"Rae"},"vendor":"Outlook","entry":"microsoft-outlook","words":{"title":"Outlook needs you to sign in again","line":"Rae can't reach Outlook until then.","sign_in":"Sign in again"}}"#

private struct Listed: Decodable {
    let reconnects: [Reconnect]
    enum CodingKeys: String, CodingKey { case reconnects }
    init(from decoder: Decoder) throws {
        reconnects = Reconnect.listed(try decoder.container(keyedBy: CodingKeys.self), .reconnects)
    }
}

private func listed(_ items: [String]) throws -> [Reconnect] {
    try JSONDecoder().decode(Listed.self, from: Data(#"{"reconnects":[\#(items.joined(separator: ","))]}"#.utf8)).reconnects
}

/// Needs you's reconnects (`reconnects` on `GET /v1/home?can=reconnect`), as the iPhone's and Android's.
let approvalsReconnectTests: [Test] = [
    Test("a reconnect reads whole, in tafs cloud's words") {
        let r = try listed([one])
        try expectEqual(r.map(\.id), ["connection:taf_1:Outlook"])
        try expectEqual(r.first?.tafID, "taf_1")
        try expectEqual(r.first?.vendor, "Outlook")
        try expectEqual(r.first?.entry, "microsoft-outlook")
        try expectEqual(r.first?.title, "Outlook needs you to sign in again")
        try expectEqual(r.first?.signIn, "Sign in again")
    },
    Test("one that doesn't read whole is left out, and the rest stay") {
        let noWords = #"{"kind":"reconnect","id":"c2","taf":{"id":"taf_2","name":"Ben"},"vendor":"Gmail"}"#
        let blank = one.replacingOccurrences(of: #""title":"Outlook needs you to sign in again""#, with: #""title":" ""#)
        let other = one.replacingOccurrences(of: #""kind":"reconnect""#, with: #""kind":"sign_in_soon""#)
        let noTaf = one.replacingOccurrences(of: #""taf":{"id":"taf_1","name":"Rae"},"#, with: "")
        try expectEqual(try listed([noWords, blank, other, noTaf, one, "7"]).map(\.id), ["connection:taf_1:Outlook"])
        let noEntry = one.replacingOccurrences(of: #""entry":"microsoft-outlook","#, with: "")
        try expect(try listed([noEntry]).first?.entry == nil, "no entry")
        try expectEqual(try listed([]).count, 0)
        try expect(try listed([one, one]).count == 1, "one connection, one row")
    },
    Test("Home asks for them, and Needs you draws them and counts them before saying nothing waits") {
        try expectEqual(Home.path, "/v1/home?can=reconnect")
        let src = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(src.contains("ForEach(model.reconnects) { ReconnectCard(reconnect: $0, open: openConnect) }"), "the rows")
        try expect(src.contains("model.reconnects.isEmpty { nothing }"), "never \"Nothing is waiting\" while one does")
        let sample = try String(contentsOfFile: "Sources/Core/shell/Sample.swift", encoding: .utf8)
        try expect(sample.contains(#"case "/v1/home", Home.path:"#), "the sample answers the read with its can")
    },
]
