import Foundation

/// Connect apps' read as tafs cloud sends it with browser batch 2 (tafs docs/api.md, "How a taf uses websites" and its
/// "Where it's read"): the two ways for the account, each browser row's way, and the saved sign-ins beside them, every
/// word as sent.
private let page = #"""
{"apps":[
  {"entry":"browser","name":"Websites","state":"connected","grant":"g_web","way":"cloud",
   "way_words":{"title":"Cloud browser","line":"Works while your computer is off."}},
  {"entry":"chrome","name":"Your Chrome","state":"connected","grant":"g_chrome","way":"chrome","chrome_name":"Office Mac",
   "way_words":{"title":"Chrome extension","line":"Works in your Chrome, where you're signed in."}},
  {"entry":"stripe","name":"Stripe","state":"connected","way":"cloud"}
],
"saved_sign_ins":[
  {"grant":"g_web","site":"supplier-portal.example","used_by":["File invoices"],"used_by_words":"used by File invoices","sign_in":{"title":"Sign in again","words":"Opens the site."},
   "health":{"state":"needs_you_soon","needs_you_by":"2026-12-02T00:00:00Z","checked_at":"2026-11-28T07:00:00Z",
    "words":{"line":"Needs you by Tue 2 Dec","why":"At 07:00, tafs opened one page of the site with your saved sign-in, without clicking anything. The site set your saved sign-in to end on 2 Dec."}}},
  {"grant":"g_web","site":"books.example","used_by":["Month end"],"health":{"state":"signed_in","checked_at":"2026-11-28T07:00:00Z","words":{"line":"Signed in · checked today 07:00"}}},
  {"grant":"g_web","site":"tax-office.example","health":{"state":"stopped","checked_at":"2026-11-28T07:55:00Z","words":{"line":"Stopped working at 07:55","why":"The site asked to sign in again."}}},
  {"grant":"g_web","site":"new.example","health":{"state":"unknown","words":{"line":"Not checked"}}},
  {"grant":"g_web","site":"odd.example","health":{"state":"maybe","words":{"line":"Not checked"}}},
  {"grant":"g_web","site":"","health":{"state":"signed_in","words":{"line":"x"}}},
  {"site":"no-grant.example","health":{"state":"signed_in","words":{"line":"x"}}},
  {"grant":"g_web","site":"broken-health.example","health":{"state":"stopped"}},
  {"grant":"g_other","site":"elsewhere.example","health":{"state":"signed_in","words":{"line":"Signed in"}}}
],
"ways":[
  {"way":"cloud","words":{"title":"Cloud browser","line":"Works while your computer is off.",
   "facts":["A fresh browser for each run, only on the sites you allow.","You sign in once, in a live view. Your password is never kept."],"status":"2 sign-ins saved"}},
  {"way":"chrome","words":{"title":"Chrome extension","line":"Works in your Chrome, where you're signed in.",
   "facts":["Uses the sign-ins already in your Chrome. Your passwords stay there.","Banks and password managers stay blocked unless your phone allows each one."]}},
  {"way":"carrier pigeon","words":{"title":"x","line":"y","facts":[]}},
  {"way":"cloud","words":{"line":"no title"}}
]}
"""#

let connectionsBrowserWaysTests: [Test] = [
    Test("a cloud site with no name, or a taf on it with none, is left out, never the page; a count of none says no line; a tafs cloud before them sends none") {
        let json = #"{"apps":[],"cloud_sites":[{"site":"a.example","tafs":[{"id":"t1","name":"Rae"},{"id":"t2"}],"needs":{"n":0,"words":"Rae needs you to sign in"}},{"tafs":[]},{"site":"b.example","tafs":[],"needs":{"n":2,"words":"2 tafs need you to sign in"}}],"cloud_sign_in":{"title":"Sign in to a site"}}"#
        let page = try JSONDecoder().decode(Apps.Page.self, from: Data(json.utf8))
        try expectEqual(page.cloudSites.map(\.site), ["a.example", "b.example"])
        try expectEqual(page.cloudSites.first?.tafs.map(\.id), ["t1"])
        try expectEqual(page.cloudSites.map(\.needsWords), [nil, "2 tafs need you to sign in"])
        try expect(page.cloudSignIn == nil, "a panel with no words isn't drawn")
        let older = try JSONDecoder().decode(Apps.Page.self, from: Data(#"{"apps":[]}"#.utf8))
        try expect(older.cloudSites.isEmpty && older.cloudSignIn == nil, "a tafs cloud before them: none")
    },
    Test("the ways say when the cloud browser isn't offered and when no Chrome is paired; unsaid, as before") {
        func way(_ json: String) throws -> BrowserWays.Way { try JSONDecoder().decode(BrowserWays.Way.self, from: Data(json.utf8)) }
        try expectEqual(try way(#"{"way":"cloud","available":false,"words":{"title":"Cloud browser","line":"L","reason":"Not offered on this account"}}"#).notOffered, "Not offered on this account")
        try expectEqual(try way(#"{"way":"cloud","available":true,"words":{"title":"Cloud browser","line":"L","reason":"R"}}"#).notOffered, nil)
        try expectEqual(try way(#"{"way":"cloud","words":{"title":"Cloud browser","line":"L","reason":"R"}}"#).notOffered, nil)
        try expectEqual(try way(#"{"way":"cloud","available":false,"words":{"title":"Cloud browser","line":"L","reason":"  "}}"#).notOffered, nil)
        try expectEqual(try way(#"{"way":"cloud","available":"no","words":{"title":"Cloud browser","line":"L","reason":"R"}}"#).notOffered, nil)
        try expect(try way(#"{"way":"chrome","paired":false,"words":{"title":"Your Chrome","line":"L"}}"#).unpairedChrome, "none paired")
        try expect(!(try way(#"{"way":"chrome","paired":true,"words":{"title":"Your Chrome","line":"L"}}"#).unpairedChrome), "paired")
        try expect(!(try way(#"{"way":"chrome","words":{"title":"Your Chrome","line":"L"}}"#).unpairedChrome), "unsaid: the grants unread")
        // Pair a Chrome on the card (Android's dead end, read back on 194): tafs cloud's no, or, unsaid, planque's list
        // read empty. A list not read, or one with a Chrome, leads nowhere; the cloud browser's card never pairs.
        let unsaid = try way(#"{"way":"chrome","words":{"title":"Your Chrome","line":"L"}}"#)
        try expect(unsaid.leadsToPairing(chromesRead: 0), "unsaid, and planque lists none: Pair a Chrome")
        try expect(!unsaid.leadsToPairing(chromesRead: nil), "unsaid, and the list not read: nothing claimed")
        try expect(!unsaid.leadsToPairing(chromesRead: 1), "unsaid, and planque lists one")
        try expect(try way(#"{"way":"chrome","paired":false,"words":{"title":"Your Chrome","line":"L"}}"#).leadsToPairing(chromesRead: nil), "tafs cloud's no")
        try expect(!(try way(#"{"way":"chrome","paired":true,"words":{"title":"Your Chrome","line":"L"}}"#).leadsToPairing(chromesRead: 0)),
                   "tafs cloud's yes wins over an empty list")
        try expect(!(try way(#"{"way":"cloud","words":{"title":"Cloud","line":"L"}}"#).leadsToPairing(chromesRead: 0)), "the cloud browser")
    },
    Test("a route a site refused shows tafs cloud's words, never a switch to the owner's Chrome; one without a refusal is as before") {
        func browsing(_ extra: String) throws -> BrowserWays.Browsing {
            try JSONDecoder().decode(BrowserWays.Browsing.self, from: Data(#"{"sites":["shop.example"],"way":"cloud","way_words":{"title":"Cloud browser","line":"Runs on its own"}\#(extra)}"#.utf8))
        }
        let sw = #","switch":{"words":{"button":"Use your Chrome instead"},"ask":"Move it to my Chrome"}"#
        let plain = try browsing(sw)
        try expectEqual(plain.switchTo?.button, "Use your Chrome instead")
        try expect(plain.refused == nil, "no refusal")
        // tafs cloud omits the switch on a refused route; if one came anyway, it isn't offered.
        let refused = #","refused":{"words":"This site refused automated browsing.","sites":["shop.example"]}"#
        let r = try browsing(sw + refused)
        try expectEqual(r.refused?.words, "This site refused automated browsing.")
        try expectEqual(r.refused?.sites, ["shop.example"])
        try expect(r.switchTo == nil, "no switch beside a refusal")
        // A refusal in any other shape has no line to draw, but still takes the switch away: never read as no refusal.
        for odd in [#","refused":{"sites":["shop.example"]}"#, #","refused":"yes""#, #","refused":[{"site":"www.shop.example"}]"#,
                    #","refused":{"words":7}"#, #","refused":{}"#] {
            let b = try browsing(sw + odd)
            try expect(b.refused == nil, "no words to draw: \(odd)")
            try expect(b.switchTo == nil, "no switch beside any refusal: \(odd)")
        }
        // null is no refusal.
        try expectEqual(try browsing(sw + #","refused":null"#).switchTo?.button, "Use your Chrome instead")
    },
    Test("Connect apps lists both ways for the account, each with its words, facts and status; an unknown way or one without words is left out") {
        let p = try AccountClient.decoder.decode(Apps.Page.self, from: Data(page.utf8))
        try expectEqual(p.ways.map(\.way), ["cloud", "chrome"])
        try expectEqual(p.ways[0].words.facts.count, 2)
        try expectEqual(p.ways[0].words.status, "2 sign-ins saved")
        try expect(p.ways[1].words.status == nil, "nothing to say: no status")
        let older = try AccountClient.decoder.decode(Apps.Page.self, from: Data(#"{"apps":[]}"#.utf8))
        try expect(older.ways.isEmpty && older.savedSignIns.isEmpty, "a tafs cloud before them: none")
    },
    Test("the saved sign-ins are read beside the ways, each with tafs cloud's health and Sign in again; one that doesn't read is left out, and odd health reads as unknown") {
        let p = try AccountClient.decoder.decode(Apps.Page.self, from: Data(page.utf8))
        let web = p.savedSignIns.filter { $0.grant == "g_web" }
        try expectEqual(web.map(\.site), ["supplier-portal.example", "books.example", "tax-office.example", "new.example", "odd.example", "broken-health.example"])
        try expectEqual(web.map { $0.health?.state }, ["needs_you_soon", "signed_in", "stopped", "unknown", "unknown", nil])
        try expectEqual(web.map { $0.health?.tone }, [.soon, .plain, .stopped, .plain, .plain, nil])
        try expectEqual(web.map { $0.health?.asksToSignIn ?? false }, [true, false, true, false, false, false])
        try expectEqual(web[0].usedBy, ["File invoices"])
        try expectEqual(web[0].usedByWords, "used by File invoices")
        try expect(web[1].usedByWords == nil, "none sent: no line beside the health")
        try expectEqual(web[0].signIn, "Sign in again")
        try expect(web[1].signIn == nil, "none offered: none drawn")
        try expectEqual(web[0].health?.words.line, "Needs you by Tue 2 Dec")
        try expect(web[0].health?.words.why?.hasPrefix("At 07:00") == true, "Why?, as sent")
        try expect(p.savedSignIns.count == 7, "the one with no site and the one with no connection are left out")
    },
    Test("a browser row carries its way and words, a chrome one its paired Chrome's name; an app sent with a way but no words draws none") {
        let p = try AccountClient.decoder.decode(Apps.Page.self, from: Data(page.utf8))
        let web = try p.apps.first { $0.entry == "browser" } ?? { throw Failure(description: "no browser row") }()
        try expectEqual(web.way, "cloud")
        try expectEqual(web.wayWords?.line, "Works while your computer is off.")
        let chrome = try p.apps.first { $0.entry == "chrome" } ?? { throw Failure(description: "no chrome row") }()
        try expectEqual(chrome.way, "chrome")
        try expectEqual(chrome.chromeName, "Office Mac")
        let stripe = try p.apps.first { $0.entry == "stripe" } ?? { throw Failure(description: "no stripe row") }()
        try expect(stripe.wayWords == nil, "no words sent: nothing drawn for its way")
    },
    Test("direction characters are taken out of a way's and a sign-in's words") {
        let json = #"{"apps":[],"saved_sign_ins":[{"grant":"g","site":"a\#u{202E}b.example","health":{"state":"stopped","words":{"line":"Stopped \#u{202E}working"}}}],"ways":[{"way":"cloud","words":{"title":"Cloud \#u{202E}browser","line":"x","facts":["\#u{202E}"]}}]}"#
        let p = try AccountClient.decoder.decode(Apps.Page.self, from: Data(json.utf8))
        try expect(!p.ways[0].words.title.unicodeScalars.contains { $0.value == 0x202E }, "title")
        try expect(p.ways[0].words.facts.isEmpty, "a fact that's only a direction character is none")
        try expect(!p.savedSignIns[0].site.unicodeScalars.contains { $0.value == 0x202E }, "site")
        try expect(!(p.savedSignIns[0].health?.words.line.unicodeScalars.contains { $0.value == 0x202E } ?? true), "line")
    },
    Test("Browsers lists every saved sign-in, as the iPad's: the first 6, then \"and {count} more\", which opens the rest; after the ways with no cloud way") {
        let p = try AccountClient.decoder.decode(Apps.Page.self, from: Data(page.utf8))
        try expectEqual(p.savedSignIns.count, 7)
        try expectEqual(BrowserWays.shown(p.savedSignIns, all: false).map(\.site), Array(p.savedSignIns.prefix(6)).map(\.site))
        try expectEqual(BrowserWays.more(p.savedSignIns.count, all: false), 1)
        try expectEqual(BrowserWays.shown(p.savedSignIns, all: true).count, 7)
        try expectEqual(BrowserWays.more(p.savedSignIns.count, all: true), nil)
        try expectEqual(BrowserWays.more(6, all: false), nil)
        try expectEqual(BrowserWays.more(0, all: false), nil)
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(words.count("connect.v2.more_sites", 1), "and 1 more")
        // Under the cloud browser when tafs cloud sends it; with none sent, after the ways.
        try expectEqual(BrowserWays.sitesAfterWays(p.ways), false)
        try expectEqual(BrowserWays.sitesAfterWays(p.ways.filter { $0.way != "cloud" }), true)
        try expectEqual(BrowserWays.sitesAfterWays([]), true)
        // Drawn in Browsers, whatever row the Apps tab has: not under a Yours row any more, as on the iPad.
        let view = try String(contentsOfFile: "Sources/App/connections/ConnectAppsView.swift", encoding: .utf8)
        try expect(view.contains("if !model.savedSignIns.isEmpty { sites }"), "every one, with or without ways")
        try expect(view.contains("SavedSignIns(signIns: BrowserWays.shown(all, all: allSites), model: model, inset: 0)"), "the first ones, then all")
        try expect(view.contains(#"Button(words.lineCount("connect.v2.more_sites", more)) { allSites = true }"#), "and {count} more opens the rest")
        try expect(!view.contains("model.savedSignIns(of: app)"), "never only under a matching Yours row")
    },
]
