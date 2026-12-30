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
        try expectEqual(Home.path, "/v1/home?can=reconnect,ran_out")
        let src = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(src.contains("case .reconnect(let r): ReconnectCard(reconnect: r) { openSignInAgain(SignInAgain(r)) }") && src.contains("model.reconnects.map(Part.reconnect)"), "the rows")
        try expect(src.contains("model.yourTurns.isEmpty, model.reconnects.isEmpty {") && src.contains("case .read: nothing"),
                   "never \"Nothing is waiting\" while one does")
        let sample = try String(contentsOfFile: "Sources/Core/shell/Sample.swift", encoding: .utf8)
        try expect(sample.contains(#"case "/v1/home", Home.path:"#), "the sample answers the read with its can")
    },
    Test("Needs you's Sign in again opens that connection's own Sign in again, on Connect apps' Apps tab, never its last tab") {
        let reconnect = try JSONDecoder().decode(Reconnect.self, from: Data(one.utf8))
        // Its app, taf and entry, for Connect apps to find the connection (`SignInAgain.opens`).
        try expectEqual(SignInAgain(reconnect), SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1"))
        let window = try String(contentsOfFile: "Sources/App/shell/SignedInView.swift", encoding: .utf8)
        try expect(window.contains("openReply: openReplyWaiting, openSignInAgain: openSignInAgain, setAsideDone:"), "Needs you, in the window")
        try expect(!window.contains("openConnect: { self.openTaf = nil; self.selection = .connectApps }, setAsideDone:"), "never Connect apps as it was left")
        let connect = try String(contentsOfFile: "Sources/App/connections/ConnectAppsView.swift", encoding: .utf8)
        guard let start = connect.range(of: "func signInAgain(_ connection: SignInAgain, tafs: [Home.Taf]) async {") else {
            throw Failure(description: "Connect apps' Sign in again")
        }
        let body = connect[start.upperBound...].prefix(200)
        try expect(body.contains("tab = .apps"), "the Apps tab, whatever was open")
        try expect(!connect.contains("tab = .browsers"), "never set to Browsers")
    },
]
