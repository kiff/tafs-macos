import Foundation

private let turnJSON = #"{"grant":"grt_1","hand":"hand_1","site":"portal.example","taf":{"id":"taf_1","name":"Month end"},"words":{"title":"Your turn on portal.example","ask":"\"Enter the code you were sent\"","until":"Open until 10:40","open":"Open","not_now":"Not now"}}"#
private let sendJSON = #"{"kind":"send","grant":"grt_2","hand":"hand_2","site":"shop.example","to":"shop.example","words":{"title":"A send waits for you","line":"Nothing was sent yet.","open":"Open","not_now":"Not now"}}"#
private let notShownJSON = #"{"kind":"send_not_shown","grant":"grt_3","hand":"hand_3","words":{"title":"A send couldn't be shown","line":"Nothing was sent.","ok":"OK"}}"#

/// Your turn (tafs docs/approvals.md, "Your turn"), as the iPhone's `YourTurnTests` and Android's `YourTurnTest`: a step a taf
/// handed its person in the hosted browser (`your_turns`) and a send it held (`held_sends`), read in tafs cloud's words, and
/// planque's two routes for them, each signed as Sign in again is.
let approvalsYourTurnTests: [Test] = [
    Test("Home reads the steps, then the held sends, each on its own with the words its kind needs") {
        let page = try JSONDecoder().decode(Home.Page.self, from: Data(("{\"tafs\":[],\"your_turns\":[" + [
            turnJSON,
            #"{"grant":"grt_4","hand":"hand_4","words":{"title":"No buttons"}}"#,
            #"{"grant":"grt_7","hand":"","words":{"title":"t","open":"o","not_now":"n"}}"#,
        ].joined(separator: ",") + "],\"held_sends\":[" + [
            sendJSON, notShownJSON,
            #"{"kind":"send_not_shown","grant":"grt_5","hand":"hand_5","words":{"title":"No OK","open":"Open","not_now":"Not now"}}"#,
            #"{"kind":"later","grant":"grt_6","hand":"hand_6","words":{"title":"t","open":"o","not_now":"n"}}"#,
        ].joined(separator: ",") + "]}").utf8))
        try expectEqual(page.yourTurns.map(\.hand), ["hand_1", "hand_2", "hand_3"])
        try expectEqual(page.yourTurns[0].kind, "turn")
        try expectEqual(page.yourTurns[0].words.ask, "\"Enter the code you were sent\"")
        try expectEqual(page.yourTurns[1].words.line, "Nothing was sent yet.")
        try expect(page.yourTurns[2].notShown, "one planque couldn't show")
        try expectEqual(page.yourTurns[2].words.ok, "OK")
        let none = try JSONDecoder().decode(Home.Page.self, from: Data(#"{"tafs":[],"your_turns":{"not":"a list"}}"#.utf8))
        try expect(none.yourTurns.isEmpty, "a list that doesn't read is none")
    },
    Test("a Your turn's view and Not now are routine routes: one POST of `{}` under the grant's hand, signed once", awaiting: {
        try expectEqual([PlanqueClient.Safe.handView(grant: "g/1", hand: "h 1"), .handDecline(grant: "g/1", hand: "h 1")].map { $0.method + " " + $0.path },
                        ["POST grants/g%2F1/hands/h%201/view", "POST grants/g%2F1/hands/h%201/decline"])
        try expectEqual([PlanqueClient.Safe.handView(grant: "g", hand: "h"), .handDecline(grant: "g", hand: "h")].map(\.routine), [true, true])
        let transport = CannedTransport([(200, #"{"view":"https://planque.kiff.dev/v/once"}"#)])
        let planque = PlanqueClient()
        planque.tenant = "t1"
        planque.deviceID = "dev_9"
        planque.transport = transport
        var signed = 0
        let data = try await planque.routine(.handView(grant: "grt_1", hand: "hand_1"), by: .approvalKey({ _ in signed += 1; return "SIG" }))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/accounts/t1/grants/grt_1/hands/hand_1/view"])
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), "{}")
        try expectEqual(signed, 1)
        try expect(try JSONDecoder().decode(SiteSignInView.self, from: data).opens, "on planque's own origin")
    }),
]
