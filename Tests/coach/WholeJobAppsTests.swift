import Foundation

private let words = try! Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))

/// A whole job's one card names one grant, the first app its draft names; every app of the job stands in KIFF's draft's
/// `connections`. With both apps connected already no sign-in card comes, so the panel lists the job's apps from the draft too.
let coachWholeJobAppsTests: [Test] = [
    Test("Coach's panel lists every app of a whole job from its draft's connections, each once, after the cards' own") {
        let grants = try AccountClient.decoder.decode([AppConnections.Grant].self, from: Data(#"""
        [{"id":"g_gmail","status":"connected","vendor":"Gmail","request":{"server":"gmail","agent":"a","tools":[{"tool":"send"}]}},
         {"id":"g_sheets","status":"connected","vendor":"Google Sheets","request":{"server":"sheets","agent":"a","tools":[{"tool":"append"}]}},
         {"id":"g_gone","status":"connected","vendor":"Gone","request":{"server":"gone","agent":"a"}}]
        """#.utf8))
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(#"""
        {"items":[{"type":"card","card":{"key":"k1","component":{"id":"a1","type":"approval","grant":"g_gmail","draft":"drf_1","waits":"owner"}}}]}
        """#.utf8))
        let draft = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"""
        {"id":"drf_1","agent_id":"a","status":"draft","version":"1",
         "connections":[{"grant":"g_gmail","digest":"d1"},{"grant":"g_sheets","digest":"d2"},{"grant":"g_unknown","digest":"d3"}]}
        """#.utf8))
        let shape = SetupShape(page: page, grants: grants, drafts: ["drf_1": draft], words)
        try expectEqual(shape.tools.map(\.vendor), ["Gmail", "Google Sheets"])
        let alone = SetupShape(page: page, grants: grants, drafts: [:], words)
        try expectEqual(alone.tools.map(\.vendor), ["Gmail"])
    },
]
