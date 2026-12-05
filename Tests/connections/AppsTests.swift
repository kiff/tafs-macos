import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let appsPage = #"""
{"apps":[
  {"entry":"reviewed:qonto-invoicing","vendor":"Qonto","title":"Qonto invoicing: reads, and invoice drafts from quotes","name":"Qonto","subtitle":"Invoicing: reads, and invoice drafts from quotes","how":"oauth","state":"connected","connected":true,"method":"sign_in","whose":"Company","used_by":[{"taf":"taf-1","name":"Refunds"}],"line":"Sign in · Connected · Used by Refunds"},
  {"entry":"connector:p:gmail","vendor":"gmail","title":"Gmail","name":"Gmail","how":"oauth","state":"needs_reconnect","connected":false,"method":"sign_in","whose":"Company","line":"Sign in · Sign in again"},
  {"entry":"connector:p:slack","vendor":"slack","title":"Slack","name":"Slack","how":"oauth","state":"available","connected":false,"method":"sign_in","line":"Sign in"},
  {"entry":"reviewed:bank","vendor":"Bank","title":"Bank","state":"needs_setup","words":"An operator sets this app up first.","line":"Key"},
  {"entry":"broken"},
  {"entry":"nameless","state":"available","name":"  "}
],"by_key":{},"next_cursor":"c2","partial":false,"removed_tafs":0}
"""#

private func cloud(_ answers: [(Int, String)]) -> (CloudClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (CloudClient(transport: transport, session: session), transport)
}

let connectionsAppsTests: [Test] = [
    Test("the Connect screen, as the iPhone's: tafs cloud's first route leads, then the other ways in its order, none reordered") {
        let app = try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"e","name":"GitHub","state":"available","routes":[{"entry":"connector:p:github","how":"oauth","holder_words":"Composio holds it"},{"entry":"github@2","how":"oauth","kind":"own"},{"entry":"github-key@1","how":"key","kind":"own","holder_words":"tafs keeps it encrypted"},{"entry":"x","how":"oauth","state":"needs_setup"}]}"#.utf8))
        let ways = Apps.connectWays(app)
        try expectEqual(ways.lead?.entry, "connector:p:github")
        try expectEqual(ways.lead.map { [$0.leadHeadingKey, $0.leadButtonKey] }, ["connect.how.sign_in", "connect.v2.sign_in_to"])
        try expectEqual(ways.others.map(\.entry), ["github@2", "github-key@1"])
        let words: (String) -> String = { ["connect.v2.key": "Key", "connect.custom.sign_in": "Sign-in"][$0] ?? $0 }
        try expectEqual(ways.lead?.line(words), "Sign-in · Composio holds it")
        try expectEqual(ways.others.map { $0.line(words) }, ["Sign-in", "Key · tafs keeps it encrypted"])
        try expectEqual(ways.others.map(\.titleKey), ["connect.v2.app_server", "connect.v2.app_key"])
        try expectEqual(ways.others.map(\.buttonKey), ["connect.apps.connect", "connect.v2.use_key"])
        // A key that tafs cloud sends first leads, as Key and Use a key: nothing is moved ahead of it.
        let keyFirst = try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"q","name":"Qonto","state":"available","routes":[{"entry":"q","how":"key","kind":"own"},{"entry":"connector:p:q","how":"oauth"}]}"#.utf8))
        try expectEqual(Apps.connectWays(keyFirst).lead.map { [$0.entry, $0.leadHeadingKey, $0.leadButtonKey] }, ["q", "connect.v2.key", "connect.v2.use_key"])
        // From a tafs cloud before `routes`: the app's own entry is its one way, a key when the app takes one.
        let bare = try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"k","name":"N","state":"available","method":"key"}"#.utf8))
        try expectEqual(Apps.connectWays(bare).lead.map { [$0.entry, String($0.key), String($0.own)] }, ["k", "true", "true"])
        try expect(Apps.connectWays(bare).others.isEmpty, "one way")
        let setUpFirst = try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"k","name":"N","state":"needs_setup"}"#.utf8))
        try expect(Apps.connectWays(setUpFirst).lead == nil, "nothing to offer before it's set up")
    },
    Test("tafs cloud's one connection model is read: each connection by taf, with its route's holder, health, since, last used and sites") {
        let json = #"""
        {"entry":"github@1","app":"github","name":"GitHub","state":"connected",
         "routes":[{"entry":"connector:p:github","kind":"managed","how":"oauth","holder":"Composio","disclaimer":"Its owner sees what your tafs send.\u202E"},
                   {"entry":"github-key@1","kind":"own","how":"key","holder":"GitHub"}],
         "connections":[{"grant":"g1","taf":{"id":"t1","name":"Release watch"},"account":"ops@shop.example","route":{"entry":"connector:p:github","how":"oauth","holder":"Composio","holder_words":"Composio holds it"},"health":{"status":"working","words":"Working"},"since":"2026-12-02","last_used":"last used today"},
                        {"grant":"g2","taf":{"id":"t2","name":"Shopping"},"route":{"entry":"github-key@1","how":"key","holder":"GitHub"},"key_kept_by":"GitHub","sites":{"access":"limited","list":["shop.example","*.example.com"]}},
                        {"grant":"g3","taf":{"id":"t3","name":"Research"},"sites":{"access":"everywhere"}},
                        {"grant":"g4"},
                        {"taf":{"id":"t5","name":"No grant"}}]}
        """#
        let app = try AccountClient.decoder.decode(Apps.App.self, from: Data(json.utf8))
        try expectEqual(app.routes.map(\.how), ["oauth", "key"])
        try expectEqual(app.routes.map(\.holder), ["Composio", "GitHub"])
        // No direction character.
        try expectEqual(app.routes.first?.disclaimer, "Its owner sees what your tafs send.")
        // A connection that doesn't read is left out, never the row.
        try expectEqual(app.connections.map(\.grant), ["g1", "g2", "g3"])
        try expectEqual(app.connections.map(\.taf.name), ["Release watch", "Shopping", "Research"])
        try expectEqual(app.connections.map(\.placedTaf), ["Release watch", "Shopping", "Research"])
        for status in ["pending", "listed", "ending"] {
            let c = try AccountClient.decoder.decode(Apps.Connection.self, from: Data(#"{"grant":"g","taf":{"id":"t","name":"Rae"},"health":{"status":"\#(status)"}}"#.utf8))
            try expect(c.placedTaf == nil, "\(status) isn't placed yet: it stays under this Mac's taf")
        }
        let approved = try AccountClient.decoder.decode(Apps.Connection.self, from: Data(#"{"grant":"g","taf":{"id":"t","name":"Rae"},"health":{"status":"approved"}}"#.utf8))
        try expectEqual(approved.placedTaf, "Rae")
        try expectEqual(app.connections[0].route?.holder, "Composio")
        try expectEqual(app.connections[0].route?.holderWords, "Composio holds it")
        try expectEqual(app.connections[0].health?.status, "working")
        try expectEqual(app.connections[0].health?.words, "Working")
        // The row's one line: tafs cloud's words only, in order, nothing worked out here.
        try expectEqual(app.connections[0].line, "ops@shop.example · Composio holds it · Working")
        try expectEqual(app.connections[0].since, "2026-12-02")
        try expectEqual(app.connections[2].line, nil)
        try expectEqual(app.connections[0].lastUsed, "last used today")
        try expectEqual(app.connections[1].keyKeptBy, "GitHub")
        try expectEqual(app.connections[1].sites?.list, ["shop.example", "*.example.com"])
        try expect(app.connections[1].sites?.full == false, "limited")
        try expect(app.connections[2].sites == nil, "an access this app doesn't know is none said")
        // A tafs cloud before the model: no connections, the row as before.
        let before = try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"github@1","name":"GitHub","state":"connected"}"#.utf8))
        try expect(before.connections.isEmpty, "none from a tafs cloud before it")
    },
    Test("one row per app: a connection through either route is listed under the app's one row, and a later page keeps it") {
        func app(_ json: String) throws -> Apps.App { try AccountClient.decoder.decode(Apps.App.self, from: Data(json.utf8)) }
        let row = try app(#"{"entry":"notion@1","app":"notion","name":"Notion","state":"connected","grant":"g_own","routes":[{"entry":"notion@1","kind":"own","state":"connected","grant":"g_own"},{"entry":"connector:p:notion","kind":"managed","state":"connected","grant":"g_managed"},{"kind":"managed"}]}"#)
        try expectEqual(row.app, "notion")
        try expectEqual(row.routes.map(\.entry), ["notion@1", "connector:p:notion"])
        try expectEqual(row.grants, ["g_own", "g_managed"])
        func grant(_ id: String, _ entry: String) throws -> AppConnections.Grant {
            try AccountClient.decoder.decode(AppConnections.Grant.self, from: Data(#"{"id":"\#(id)","status":"connected","entry":"\#(entry)","request":{"server":"s","agent":"a"}}"#.utf8))
        }
        let grants = [try grant("g_own", "notion@1"), try grant("g_managed", "connector:p:notion"), try grant("g_other", "connector:p:notion"), try grant("g_gmail", "connector:p:gmail")]
        try expectEqual(AppConnections.connections(of: row, in: grants).map(\.id), ["g_own", "g_managed", "g_other"])
        // A tafs cloud before it: the row is its entry's alone, as before.
        let before = try app(#"{"entry":"notion@1","name":"Notion","state":"connected","grant":"g_own"}"#)
        try expectEqual(before.rowKey, "notion@1")
        try expectEqual(AppConnections.connections(of: before, in: grants).map(\.id), ["g_own"])

        // A direct Stripe connection on page 1, Stripe again on page 2 by its managed route only: the direct one keeps its
        // row, with both routes; a later row the person holds too takes the spot, still with both.
        let direct = try app(#"{"entry":"stripe","app":"stripe","name":"Stripe","state":"connected","grant":"g_direct","routes":[{"entry":"stripe","kind":"own","state":"connected","grant":"g_direct"}]}"#)
        let offered = try app(#"{"entry":"connector:p:stripe","app":"stripe","name":"Stripe","state":"available","routes":[{"entry":"connector:p:stripe","kind":"managed","state":"available"}]}"#)
        let kept = Apps.merged([direct], [offered])
        try expectEqual(kept.map(\.entry), ["stripe"])
        try expectEqual(kept[0].routes.map(\.entry), ["stripe", "connector:p:stripe"])
        let managed = try app(#"{"entry":"connector:p:stripe","app":"stripe","name":"Stripe","state":"connected","grant":"g_managed","routes":[{"entry":"connector:p:stripe","kind":"managed","state":"connected","grant":"g_managed"}]}"#)
        let both = Apps.merged([direct], [managed])
        try expectEqual(both.map(\.entry), ["connector:p:stripe"])
        try expectEqual(both[0].grants, ["g_managed", "g_direct"])
        // A new app goes after; rows stay one per app.
        let more = Apps.merged([direct], [try app(#"{"entry":"connector:p:slack","app":"slack","name":"Slack","state":"available"}"#)])
        try expectEqual(more.map(\.rowKey), ["stripe", "slack"])
    },
    Test("the removed tafs unread: tafs cloud's note is kept as sent, and an empty or missing one is none") {
        func page(_ more: String) throws -> Apps.Page {
            try JSONDecoder().decode(Apps.Page.self, from: Data(#"{"apps":[],"removed_tafs":[]\#(more)}"#.utf8))
        }
        let note = "Removed tafs couldn't be read just now, so none are offered to clear. Try again later."
        try expectEqual(try page(#","removed_tafs_unread":true,"removed_tafs_note":"\#(note)""#).removedTafsNote, note)
        try expectEqual(try page("").removedTafsNote, nil)
        try expectEqual(try page(#","removed_tafs_note":"   ""#).removedTafsNote, nil)
        try expectEqual(try page(#","removed_tafs_note":7"#).removedTafsNote, nil)
    },
    Test("the catalog is read as tafs cloud sends it, and a row that doesn't read is left out", awaiting: {
        let (client, transport) = cloud([(200, appsPage)])
        let page = try await client.apps()
        try expectEqual(transport.sent[0].path, "/v1/connect/apps?q=")
        try expectEqual(page.apps.map(\.name), ["Qonto", "Gmail", "Slack", "Bank"])
        try expectEqual(page.apps[0].subtitle, "Invoicing: reads, and invoice drafts from quotes")
        try expectEqual(page.apps[0].line, "Sign in · Connected · Used by Refunds")
        try expectEqual(page.apps[0].whose, "Company")
        try expectEqual(page.apps.map(\.howKey), ["connect.how.sign_in", "connect.how.sign_in", "connect.how.sign_in", "connect.how.sign_in"])
        try expectEqual(page.apps.map(\.usedBy), [["Refunds"], [], [], []])
        try expectEqual(page.apps[3].words, "An operator sets this app up first.")
        try expectEqual(page.nextCursor, "c2")
        try expectEqual(page.partial, false)
    }),
    Test("yours are the connected and the ones to sign in again; the key called vendor is never a name") {
        let page = try AccountClient.decoder.decode(Apps.Page.self, from: Data(appsPage.utf8))
        try expectEqual(page.apps.filter(\.isYours).map(\.name), ["Qonto", "Gmail"])
        try expectEqual(page.apps.filter(\.needsReconnect).map(\.name), ["Gmail"])
        // A row with only a vendor has nothing to read as: it is left out, not named by its key.
        let vendorOnly = #"{"apps":[{"entry":"e","vendor":"gmail","state":"available"}]}"#
        try expectEqual(try AccountClient.decoder.decode(Apps.Page.self, from: Data(vendorOnly.utf8)).apps.count, 0)
    },
    Test("a sign-in no taf uses yet is under Yours and opens its connections, where it can be ended; it has no Connect") {
        let json = #"""
        {"apps":[{"entry":"connector:p:pipedrive","vendor":"pipedrive","title":"Pipedrive","name":"Pipedrive","how":"oauth",
          "state":"signed_in","grant":"g-pipedrive","connected":false,"method":"sign_in","whose":"Company","used_by":[],
          "line":"Sign in · Signed in · Not used by any taf","needed_by":[]}]}
        """#
        let app = try AccountClient.decoder.decode(Apps.Page.self, from: Data(json.utf8)).apps[0]
        try expect(app.isYours && app.isSignedIn && app.opensConnections, "yours, signed in, opens")
        try expect(!app.isConnected && !app.needsReconnect, "neither connected nor to sign in again")
        try expectEqual(app.line, "Sign in · Signed in · Not used by any taf")
        try expect(AppConnections.opens(app, in: []), "opens even before its connection is read")
    },
    Test("tafs cloud's Connect apps contract: every sign-in the account holds is under Yours, the unused one opening its connections") {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/connect-apps.json"))
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any], let answer = object["answer"] else {
            throw Failure(description: "connect-apps.json has no answer")
        }
        let page = try AccountClient.decoder.decode(Apps.Page.self, from: JSONSerialization.data(withJSONObject: answer))
        try expectEqual(page.apps.filter(\.isYours).map(\.name), ["Gmail", "Stripe", "Pipedrive"])
        let pipedrive = try page.apps.first { $0.name == "Pipedrive" } ?? { throw Failure(description: "no Pipedrive row") }()
        try expect(pipedrive.isSignedIn && pipedrive.opensConnections && !pipedrive.isConnected, "signed in, opens, not connected")
        try expectEqual(pipedrive.line, "Sign in · Signed in · Not used by any taf")
        // Who uses each of the account's own, alone: the grey line under its status.
        try expectEqual(pipedrive.usageWords, "Not used by any taf")
        try expectEqual(page.apps.first { $0.name == "Stripe" }?.usageWords, "Used by Rae")
        try expect(page.apps.filter { !$0.isYours }.allSatisfy { $0.usedByWords == nil }, "an app to connect says nothing of use")
    },
    Test("used_by_words: the words, nothing when sent empty (only a taf the person can't see uses it), and the older rows when absent") {
        func row(_ extra: String) throws -> Apps.App {
            try AccountClient.decoder.decode(Apps.App.self, from: Data(#"{"entry":"stripe@3","name":"Stripe","state":"connected","line":"Sign in · Connected","used_by":[{"taf":"t1","name":"Rae"}]\#(extra)}"#.utf8))
        }
        try expectEqual(try row(#","used_by_words":"Used by Rae""#).usageWords, "Used by Rae")
        let hidden = try row(#","used_by_words":"""#)
        try expect(hidden.usedByWords == "" && hidden.usageWords == nil, "sent empty: nothing is said of use")
        let older = try row("")
        try expect(older.usedByWords == nil && older.usedBy == ["Rae"], "absent: the older rows, from used_by")
    },
    Test("a search is escaped and cut, a cursor continues it, and an answer with no list is unreadable", awaiting: {
        let (client, transport) = cloud([(200, appsPage), (200, appsPage)])
        _ = try await client.apps("Qonto & co/..", cursor: "a+b")
        try expectEqual(transport.sent[0].path, "/v1/connect/apps?q=Qonto%20%26%20co%2F%2E%2E&cursor=a%2Bb")
        _ = try await client.apps(String(repeating: "x", count: 130))
        try expectEqual(transport.sent[1].path, "/v1/connect/apps?q=" + String(repeating: "x", count: 100))
        for body in ["{}", "<html>"] {
            do { _ = try await cloud([(200, body)]).0.apps(); throw Failure(description: "\(body) was read") } catch let error as KIFFError { try expectEqual(error, .unreadable) }
        }
    }),
    Test("how an app connects is a shared line in every shipped language, by the iPad's rule") {
        let folder = URL(fileURLWithPath: ".shared/app/strings")
        for language in try Words.shipped(folder: folder) {
            let words = try Words(language: language, folder: folder)
            for key in ["connect.how.sign_in", "connect.how.key", "connect.apps.used_by"] { try expect(words(key) != key, "\(key) in \(language)") }
        }
        func how(_ fields: String) throws -> String {
            try JSONDecoder().decode(Apps.App.self, from: Data(#"{"entry":"e","name":"N","state":"available"\#(fields)}"#.utf8)).howKey
        }
        // method first; an older tafs cloud's how; anything else is Sign in, as on the iPad.
        try expectEqual(try how(#","method":"key","how":"oauth""#), "connect.how.key")
        try expectEqual(try how(#","how":"key""#), "connect.how.key")
        try expectEqual(try how(#","method":"carrier_pigeon""#), "connect.how.sign_in")
        try expectEqual(try how(""), "connect.how.sign_in")
    },
    Test("which tafs use a connection are its used_by names, and a user that doesn't read is left out") {
        let json = #"{"entry":"e","name":"N","state":"connected","used_by":[{"taf":"t1","name":"Refunds"},{"taf":"t2"},7,{"taf":"t3","name":" "},{"taf":"t4","name":"Invoices"}]}"#
        let app = try JSONDecoder().decode(Apps.App.self, from: Data(json.utf8))
        try expectEqual(app.usedBy, ["Refunds", "Invoices"])
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(words("connect.apps.used_by", ["tafs": words.list(["Refunds"])]), "Used by Refunds")
        try expect(words.list(["Refunds", "Invoices"]).contains("Invoices"), "both names")
    },
    Test("a logo is kept only as tafs cloud's own /v1/logos/ path, and nothing stands in for one it didn't send") {
        let key = String(repeating: "0a", count: 16)
        try expectEqual(Apps.logoPath("/v1/logos/\(key)"), "/v1/logos/\(key)")
        for path in ["https://elsewhere.example/x.png", "/v1/logos/\(key)0", "/v1/logos/\(key.uppercased())", "/v1/logos/../me", "/v1/logos/"] {
            try expect(Apps.logoPath(path) == nil, path)
        }
        let json = #"{"apps":[{"entry":"a","name":"A","state":"connected","logo":"/v1/logos/"# + key + #""},{"entry":"b","name":"B","state":"available","logo":"https://elsewhere.example/b.png"},{"entry":"c","name":"C","state":"available"}]}"#
        let page = try AccountClient.decoder.decode(Apps.Page.self, from: Data(json.utf8))
        try expectEqual(page.apps.map(\.logoURL?.absoluteString), [CloudClient.base + "/v1/logos/" + key, nil, nil])
    },
    Test("a row ends as the iPad's: a check when connected, nothing to set up first, else Connect or Sign in again") {
        let page = try AccountClient.decoder.decode(Apps.Page.self, from: Data(appsPage.utf8))
        try expectEqual(page.apps.map(\.isConnected), [true, false, false, false])
        try expectEqual(page.apps.map(\.needsSetup), [false, false, false, true])
        try expectEqual(page.apps.map(\.needsReconnect), [false, true, false, false])
    },
    Test("by_key says Coach can connect an app that isn't listed; anything but true reads as false") {
        func byKey(_ value: String) throws -> Bool {
            try AccountClient.decoder.decode(Apps.Page.self, from: Data((#"{"apps":[],"by_key":"# + value + "}").utf8)).byKey
        }
        try expectEqual(try byKey("true"), true)
        try expectEqual(try byKey("false"), false)
        try expectEqual(try byKey("{}"), false)
        try expectEqual(try AccountClient.decoder.decode(Apps.Page.self, from: Data(#"{"apps":[]}"#.utf8)).byKey, false)
    },
]
