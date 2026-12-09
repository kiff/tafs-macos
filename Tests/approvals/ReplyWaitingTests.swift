import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

/// Home with a taf's questions, as tafs cloud sends `replies_waiting` (kiff/tafs `docs/api.md#replies-waiting`): two it can
/// open, a second row for the first run, and rows missing their chat, their way in, their taf, or not an object.
let repliesWaitingHome = #"""
{"tafs":[{"id":"taf-aaaa0000000000000000","name":"Refunds","kiff_agent":"agent_refunds","state":"working"}],
 "needs_you":{"count":2,"words":"2 need you."},
 "replies_waiting":[
  {"taf":{"id":"taf-aaaa0000000000000000","name":"Refunds"},"run":"run_1","session":"sess_1","card":"q1","question":"Which shop?","choices":["Decathlon","Fnac"],"since":"2026-12-09T09:00:00Z","until":"2026-12-10T09:00:00Z","words":{"line":" Which shop?: Refunds is waiting for your answer since 9 Dec. ","open":"Open"}},
  {"taf":{"id":"taf-aaaa0000000000000000","name":"Refunds"},"run":"run_2","session":"sess_2","card":"q2","question":"Anything to add?","choices":[],"words":{"line":"Anything to add?: Refunds is waiting for your answer since 9 Dec.","open":"Open"}},
  {"taf":{"id":"taf-aaaa0000000000000000","name":"Refunds"},"run":"run_1","session":"sess_1","card":"q3","words":{"line":"The same run again.","open":"Open"}},
  {"taf":{"id":"taf-aaaa0000000000000000"},"run":"run_3","card":"q4","words":{"line":"No chat.","open":"Open"}},
  {"taf":{"id":"taf-aaaa0000000000000000"},"run":"run_4","session":"sess_4","words":{"line":"No way in."}},
  {"run":"run_5","session":"sess_5","words":{"line":"No taf.","open":"Open"}},
  7]}
"""#

/// A taf's chat with its question waiting, a question answered, and one with no choices (answered in words).
private let questionThread = #"""
{"working":false,"items":[
  {"type":"card","card":{"key":"sess_1:q1","session":"sess_1","component":{"id":"q1","type":"ask_owner","text":"Which shop should I search?","options":[{"label":"Decathlon","value":"decathlon"},{"label":"Fnac","value":"fnac"}]}}},
  {"type":"card","card":{"key":"sess_1:q0","session":"sess_1","answer":{"state":"answered","words":"Fnac"},"component":{"id":"q0","type":"ask_owner","text":"Which shop?","options":[{"label":"Fnac","value":"fnac"}]}}},
  {"type":"card","card":{"key":"sess_1:q2","session":"sess_1","component":{"id":"q2","type":"ask_owner","text":"Anything to add?"}}}
]}
"""#

private func questions() throws -> [Thread.Card] {
    try JSONDecoder().decode(Thread.Page.self, from: Data(questionThread.utf8)).items.compactMap { if case .card(let card, _) = $0 { return card } else { return nil } }
}

let approvalsReplyWaitingTests: [Test] = [
    Test("Home's taf questions are listed only where they can be opened, one per run, in tafs cloud's order and words") {
        let page = try AccountClient.decoder.decode(Home.Page.self, from: Data(repliesWaitingHome.utf8))
        try expectEqual(page.repliesWaiting.map(\.run), ["run_1", "run_2"])
        try expectEqual(page.repliesWaiting.map(\.session), ["sess_1", "sess_2"])
        try expectEqual(page.repliesWaiting[0].taf, "taf-aaaa0000000000000000")
        try expectEqual(page.repliesWaiting[0].tafName, "Refunds")
        try expectEqual(page.repliesWaiting[0].card, "q1")
        try expectEqual(page.repliesWaiting[0].words.line, "Which shop?: Refunds is waiting for your answer since 9 Dec.")
        try expectEqual(page.repliesWaiting[0].words.open, "Open")
        // The rest of Home reads as before.
        try expectEqual(page.tafs.count, 1)
        try expectEqual(page.needsYouCount, 2)
    },
    Test("a Home without the list, or with a list that isn't one, has none and still reads") {
        let none = try AccountClient.decoder.decode(Home.Page.self, from: Data(#"{"tafs":[]}"#.utf8))
        try expectEqual(none.repliesWaiting, [])
        let odd = try AccountClient.decoder.decode(Home.Page.self, from: Data(#"{"tafs":[],"replies_waiting":{"run":"r"}}"#.utf8))
        try expectEqual(odd.repliesWaiting, [])
    },
    Test("a taf's question is a choice with the taf's own options while it waits, and words alone without any") {
        let all = try questions()
        try expectEqual(all.map(\.isQuestion), [true, true, true])
        try expectEqual(all[0].isChoice, true)
        try expectEqual(all[0].waitsForPerson, true)
        try expectEqual(all[0].options.map(\.label), ["Decathlon", "Fnac"])
        try expectEqual(all[0].drawsAsChoice, true)
        // Answered: no longer waits, drawn as its answer.
        try expectEqual(all[1].waitsForPerson, false)
        try expectEqual(all[1].answered, "Fnac")
        // No choices: it waits, and a typed reply answers it; there's nothing to click.
        try expectEqual(all[2].isChoice, false)
        try expectEqual(all[2].waitsForPerson, true)
        // It's words, never a signature.
        try expectEqual(all.map(\.grants), [false, false, false])
    },
    Test("a choice answers the question as data, with the chat it waits in, as tafs cloud's answer route takes it", awaiting: {
        let all = try questions()
        guard all.count == 3 else { throw Failure(description: "the chat keeps its taf's questions: \(all.count) of 3 read") }
        let transport = CannedTransport([(200, "{}")])
        let client = CloudClient(transport: transport, session: session)
        try await client.answer(all[0], with: all[0].options[1], in: "taf-aaaa0000000000000000")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf-aaaa0000000000000000/components/q1/answer")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[0].body), ["answer": "fnac", "session": "sess_1"])
        // Never an option that isn't the question's own.
        do {
            try await client.answer(all[0], with: .init(label: "Amazon", value: "amazon"), in: "taf-aaaa0000000000000000")
            throw Failure(description: "an option that isn't the card's was sent")
        } catch let refusal as CloudRefusal where refusal.status == 0 {}
        try expectEqual(transport.sent.count, 1)
    }),
    Test("Needs you counts the questions only where Home sends no count: Home's count already holds them") {
        var parts = NeedsYouCount.Parts(home: nil, held: 1, questions: 2)
        try expectEqual(NeedsYouCount.count(parts), 3)
        parts.home = 2
        try expectEqual(NeedsYouCount.count(parts), 2)
    },
]
