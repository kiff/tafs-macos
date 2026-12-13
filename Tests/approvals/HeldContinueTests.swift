import Foundation

private let words = try! Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let approvalsHeldContinueTests: [Test] = [
    Test("once KIFF takes a held call's answer, tafs cloud is asked to continue that taf's run, by its id and the hold's", awaiting: {
        let transport = CannedTransport([(200, #"{"run":"run_1","status":"running"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        try await cloud.continueHeld(taf: "taf 1", hold: "exc/9")
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/tafs/taf%201/holds/exc%2F9/continue"])
        try expectEqual(transport.sent[0].headers["Authorization"], "Bearer tok")
    }),
    Test("a run that had already ended says so in tafs cloud's words, never silence", awaiting: {
        let ended = #"{"error":"no run of this taf waits on that held call","code":"run_ended","words":"You approved it after the run had ended, so nothing ran."}"#
        let cloud = CloudClient(transport: CannedTransport([(404, ended)]), session: session)
        do {
            try await cloud.continueHeld(taf: "taf_1", hold: "exc_1")
            throw Failure(description: "a 404 was taken")
        } catch let refusal as CloudRefusal {
            try expectEqual(refusal.code, "run_ended")
            try expectEqual(HeldContinue.said(words, summary: "Refund order 4417", error: refusal), "You approved it after the run had ended, so nothing ran.")
        }
    }),
    Test("a run KIFF's alert already continued says nothing, and taken says nothing") {
        try expectEqual(HeldContinue.said(words, summary: "Refund", error: nil), nil)
        let wentOn = CloudRefusal(status: 409, body: Data(#"{"error":"the run has ended: send it as a new message"}"#.utf8))
        try expectEqual(HeldContinue.said(words, summary: "Refund", error: wentOn), nil)
    },
    Test("the continue answer names the chat that asked, read leniently, as the iPad's HeldContinued", awaiting: {
        let named = CannedTransport([(200, #"{"status":"running","chat":{"taf":"taf_1","session":" s_9 "}}"#)])
        let chat = try await CloudClient(transport: named, session: session).continueHeld(taf: "taf_1", hold: "exc_1")
        try expectEqual(chat, HeldContinue.AskingChat(taf: "taf_1", session: "s_9"))
        for odd in [#"{"status":"running"}"#, #"{"chat":{"taf":"taf_1"}}"#, #"{"chat":{"taf":"","session":"s"}}"#,
                    #"{"chat":{"taf":7,"session":"s"}}"#, #"{"chat":"taf_1"}"#, #"[]"#, ""] {
            try expect(HeldContinue.askingChat(Data(odd.utf8)) == nil, odd)
        }
    }),
    Test("back to the chat that asked only for the held call's own taf, or Coach's, as the iPad's backTo") {
        let own = HeldContinue.AskingChat(taf: "taf_1", session: "s_1")
        let coach = HeldContinue.AskingChat(taf: "setup", session: "s_2")
        let other = HeldContinue.AskingChat(taf: "taf_2", session: "s_3")
        try expectEqual(HeldContinue.backTo(own, heldBy: "taf_1"), own)
        try expectEqual(HeldContinue.backTo(coach, heldBy: "taf_1"), coach)
        try expectEqual(HeldContinue.backTo(other, heldBy: "taf_1"), nil)
        try expectEqual(HeldContinue.backTo(nil, heldBy: "taf_1"), nil)
    },
    Test("a step names the chat its run waits in, when tafs cloud does") {
        let named = try JSONDecoder().decode(YourStep.self, from: Data(#"{"handoff":"h1","session":" s_4 ","taf":{"id":"taf_1"}}"#.utf8))
        try expectEqual(named.session, "s_4")
        for odd in [#"{"handoff":"h1"}"#, #"{"handoff":"h1","session":3}"#] {
            try expect(try JSONDecoder().decode(YourStep.self, from: Data(odd.utf8)).session == "", odd)
        }
    },
    Test("any other refusal, or tafs cloud not reached, says what didn't go through and why") {
        let refused = CloudRefusal(status: 500, body: Data(#"{"error":"the agents service didn't answer"}"#.utf8))
        try expectEqual(HeldContinue.said(words, summary: "Refund", error: refused), "“Refund” didn't go through. the agents service didn't answer")
        try expectEqual(HeldContinue.said(words, summary: "Refund", error: URLError(.notConnectedToInternet)),
                        "“Refund” didn't go through. It didn't reach the server. Try again once you're online.")
    },
]
