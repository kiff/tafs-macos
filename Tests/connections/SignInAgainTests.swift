import Foundation

private func outlook(_ more: String = "") throws -> Apps.App {
    try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"microsoft-outlook","name":"Outlook","state":"needs_reconnect"\#(more)}"#.utf8))
}

private func grant(_ id: String, _ agent: String, status: String = "needs_reconnect", more: String = "") throws -> AppConnections.Grant {
    try JSONDecoder().decode(AppConnections.Grant.self, from: Data(#"{"id":"\#(id)","status":"\#(status)","entry":"microsoft-outlook","vendor":"Outlook","request":{"server":"o","agent":"\#(agent)"}\#(more)}"#.utf8))
}

private let inbox = #"{"kiff_agent":"a_inbox","id":"taf_1","name":"Inbox summaries","state":"working"}"#

/// A connection's Sign in again from Your brief or Needs you (`SignInAgain`): neither item names the connection, so it's
/// found among the account's connections and opened on its own Sign in again, on Connect apps' Apps tab.
let signInAgainTests: [Test] = [
    Test("Sign in again finds the taf's connection that needs it, by entry or by the app's name, and opens its row's own Sign in again") {
        let tafs = [try AccountClient.decoder.decode(Home.Taf.self, from: Data(inbox.utf8))]
        let app = try outlook()
        let grants = [try grant("g_other", "a_other", status: "connected"), try grant("g_out", "a_inbox")]
        let want = SignInAgain.Opens.connection(app, grant: "g_out", gate: "g_out|fix", page: false)
        // By its entry, for its taf's KIFF agent.
        try expectEqual(SignInAgain.opens(SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1"), apps: [app], grants: grants, tafs: tafs), want)
        // No entry: by the app's name, as the brief's `ref.id` names it.
        try expectEqual(SignInAgain.opens(SignInAgain(app: "outlook", taf: "taf_1"), apps: [app], grants: grants, tafs: tafs), want)
        // tafs cloud's placing names it when the taf isn't listed on this Mac.
        let placed = try outlook(#","connections":[{"grant":"g_out","taf":{"id":"taf_1","name":"Inbox summaries"}}]"#)
        try expectEqual(SignInAgain.opens(SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1"), apps: [placed], grants: grants, tafs: []),
                        .connection(placed, grant: "g_out", gate: "g_out|fix", page: false))
        // One the item names is taken as named.
        try expectEqual(SignInAgain.opens(SignInAgain(app: "Outlook", taf: "taf_9", grant: "g_out"), apps: [app], grants: grants, tafs: tafs), want)
    },
    Test("planque's own row signs in again on its page, by its action's place; a provider's or a waiting one has no Sign in again to press") {
        let tafs = [try AccountClient.decoder.decode(Home.Taf.self, from: Data(inbox.utf8))]
        let app = try outlook()
        let row = try grant("g_out", "a_inbox", more: #","health":{"ok":false,"words":"Signed out"},"actions":[{"id":"remove","words":"Remove","how":"delete"},{"id":"sign_in_again","words":"Sign in again","how":"approve"}]"#)
        let s = SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1")
        try expectEqual(SignInAgain.opens(s, apps: [app], grants: [row], tafs: tafs), .connection(app, grant: "g_out", gate: "1", page: true))
        let none = try grant("g_out", "a_inbox", more: #","health":{"ok":false,"words":"Signed out"},"actions":[{"id":"remove","words":"Remove","how":"delete"}]"#)
        try expectEqual(SignInAgain.opens(s, apps: [app], grants: [none], tafs: tafs), .connection(app, grant: "g_out", gate: nil, page: true))
    },
    Test("with no connection to name, that app's connections open; with no app, Connect apps' Apps tab") {
        let tafs = [try AccountClient.decoder.decode(Home.Taf.self, from: Data(inbox.utf8))]
        let app = try outlook()
        let two = [try grant("g_a", "a_a"), try grant("g_b", "a_b")]
        // Two that need it and no taf named: neither is guessed.
        try expectEqual(SignInAgain.opens(SignInAgain(app: "Outlook"), apps: [app], grants: two, tafs: tafs), .app(app))
        // One that needs it, no taf named: that one.
        try expectEqual(SignInAgain.opens(SignInAgain(app: "Outlook"), apps: [app], grants: [two[0]], tafs: tafs), .connection(app, grant: "g_a", gate: "g_a|fix", page: false))
        // A taf named whose connection isn't among them: never another taf's.
        try expectEqual(SignInAgain.opens(SignInAgain(app: "Outlook", taf: "taf_1"), apps: [app], grants: [two[0]], tafs: tafs), .app(app))
        // Connections not read on this Mac: the app's page, which says so.
        try expectEqual(SignInAgain.opens(SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1"), apps: [app], grants: [], tafs: tafs), .app(app))
        try expectEqual(SignInAgain.opens(SignInAgain(entry: "gmail", app: "Gmail", taf: "taf_1"), apps: [app], grants: [], tafs: tafs), .apps)
        try expectEqual(SignInAgain.opens(SignInAgain(app: " "), apps: [app], grants: [], tafs: tafs), .apps)
    },
    Test("Needs you's reconnect names its app, taf and entry; a blank entry or grant is none") {
        let reconnect = try JSONDecoder().decode(Reconnect.self, from: Data(#"{"kind":"reconnect","id":"connection:taf_1:Outlook","taf":{"id":"taf_1","name":"Inbox summaries"},"vendor":"Outlook","entry":"microsoft-outlook","words":{"title":"Outlook needs you to sign in again","line":"Inbox summaries can't reach Outlook until then.","sign_in":"Sign in again"}}"#.utf8))
        try expectEqual(SignInAgain(reconnect), SignInAgain(entry: "microsoft-outlook", app: "Outlook", taf: "taf_1"))
        try expectEqual(SignInAgain(entry: " ", app: "Outlook", grant: "").entry, nil)
        try expectEqual(SignInAgain(entry: " ", app: "Outlook", grant: "").grant, nil)
    },
]
