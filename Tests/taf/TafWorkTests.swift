import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

private let workAnswer = #"""
{"summary":{"status":"idle","line":"Nothing matched, so nothing ran","needs_you":0},
 "requests":[
   {"id":"r1","at":"2026-11-15T07:00:00Z","state":"done","line":"Refunded order 4471","credits":{"credits":34,"counted":true,"words":"34 credits"},
    "deliveries":[{"place":"door_reply","state":"given_up","line":"The reply wasn't delivered","send_again":true},
                  {"place":"action","key":"slack-post","state":"not_sent","line":"Not posted to Slack","send_again":true}]},
   {"id":"r2","at":"2026-11-15T09:00:00Z","state":"needs_you","line":"Waiting for you"}
 ],
 "skipped":[{"due":"2026-11-15T08:00:00Z","why":"busy","words":"Skipped 08:00: still busy"}],
 "health":{"level":"at_risk","lines":["Nothing matched, so nothing ran. Narrow it with Coach."]},
 "oldest_waiting":{"since":"2026-11-15T04:00:00Z","words":"Oldest case waiting 5 h","late":true},
 "promise":{"hours":4}}
"""#

let tafWorkTests: [Test] = [
    Test("Results go to's Not sent lists the requests whose reply was given up on, as the iPad's notSent") {
        let work = try AccountClient.decoder.decode(TafWork.self, from: Data(workAnswer.utf8))
        // r1 has deliveries to send again; r2 waits on its owner and has none; a skipped firing is never one.
        try expectEqual(work.unsent.map(\.id), ["r1"])
        try expectEqual(work.unsent.first?.line, "Refunded order 4471")
        try expectEqual(work.unsent.first?.deliveries.first(where: \.sendAgain)?.sendPlace, "door_reply")
        // A delivery that wasn't given up on is no reason to list its request.
        let sent = workAnswer.replacingOccurrences(of: #""send_again":true"#, with: #""send_again":false"#)
        try expectEqual(try AccountClient.decoder.decode(TafWork.self, from: Data(sent.utf8)).unsent, [])
    },
    Test("a taf's work reads as the iPad's TafWork: its rows newest first, its oldest waiting case, the owner's promise") {
        let work = try AccountClient.decoder.decode(TafWork.self, from: Data(workAnswer.utf8))
        try expectEqual(work.rows.map(\.id).first, "r|r2")
        try expectEqual(work.rows.count, 3)
        try expectEqual(work.oldestWaiting, TafWork.OldestWaiting(words: "Oldest case waiting 5 h", late: true))
        try expectEqual(work.promiseHours, 4)
        try expectEqual(work.requests[0].deliveries.map(\.sendPlace), ["door_reply", "slack-post"])
        // An idle taf's line is its health's first reason: said once, by the health.
        try expectEqual(work.shownLine(health: work.health), nil)
        try expectEqual(work.shownLine(health: nil), "Nothing matched, so nothing ran")
    },
    Test("a work with none of its parts, or parts that aren't theirs, reads as nothing to say, never a failed read") {
        let bare = try AccountClient.decoder.decode(TafWork.self, from: Data(#"{}"#.utf8))
        try expectEqual(bare.rows.count, 0)
        try expectEqual(bare.line, nil)
        let odd = try AccountClient.decoder.decode(TafWork.self, from: Data(#"{"summary":{"line":"  "},"oldest_waiting":{"words":" "},"promise":{"hours":0},"health":7}"#.utf8))
        try expectEqual(odd.line, nil)
        try expectEqual(odd.oldestWaiting, nil)
        try expectEqual(odd.promiseHours, nil)
        try expectEqual(odd.health, nil)
    },
    Test("Answer within is said in whole days where it can be, else hours, and Not set with none") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(TafWork.promise(nil, words: words), "Not set")
        try expectEqual(TafWork.promise(1, words: words), "1 hour")
        try expectEqual(TafWork.promise(8, words: words), "8 hours")
        try expectEqual(TafWork.promise(24, words: words), "1 day")
        try expectEqual(TafWork.promise(168, words: words), "7 days")
        try expectEqual(TafWork.Failure.notSentAgain(why: "Offline.").line(words), "It wasn't sent again. Offline.")
    },
    Test("the work is read by the taf's id; the promise is put in hours, or null to clear it; Send again posts to the place", awaiting: {
        let transport = CannedTransport([(200, workAnswer), (200, "{}"), (200, "{}"), (200, #"{"state":"sent"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        _ = try await cloud.work(of: "taf/1")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/tafs/taf%2F1/work")
        try await cloud.setPromise(of: "taf-1", hours: 24)
        try expectEqual(transport.sent[1].method + " " + transport.sent[1].path, "PUT /v1/tafs/taf-1/promise")
        try expectEqual(String(decoding: transport.sent[1].body, as: UTF8.self), #"{"hours":24}"#)
        try await cloud.setPromise(of: "taf-1", hours: nil)
        try expectEqual(String(decoding: transport.sent[2].body, as: UTF8.self), #"{"hours":null}"#)
        try await cloud.sendAgain(of: "taf-1", run: "r1", place: "slack-post")
        try expectEqual(transport.sent[3].method + " " + transport.sent[3].path, "POST /v1/tafs/taf-1/requests/r1/deliveries/slack-post/send")
    }),
    Test("a taf's Activity reads its work itself, so Its work and Answer within show for a healthy taf too (sources)") {
        let tab = try String(contentsOfFile: "Sources/App/taf/TafTabsView.swift", encoding: .utf8)
        let panel = try String(contentsOfFile: "Sources/App/taf/TafWorkPanel.swift", encoding: .utf8)
        guard let start = tab.range(of: "struct TafActivityTab: View {") else { throw Failure(description: "the Activity tab") }
        // On the tab's scroll view, which is always there: a task on the panel's empty group never ran.
        try expect(tab[start.lowerBound...].contains(".task { await model.loadWork() }"), "the tab reads the work")
        try expect(!panel.contains(".task"), "the panel reads nothing itself")
        try expect(panel.contains("if let work = model.work, manages { promiseRow(work.promiseHours) }"), "Answer within, for whoever manages it, once read")
        try expect(tab.contains("TafWorkPanel(model: model, homeHealth: taf.health, manages: manages, openUsage: openUsage,"), "with whether this person manages it")
    },
]
