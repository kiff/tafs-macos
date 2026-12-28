import Foundation

let coachWorkRowsTests: [Test] = [
    Test("tries of one step after a failure fold into one row with the last outcome, as the iPad's WorkLog.rows") {
        let rows = WorkRows.rows([("Connect Mail", .error), ("Connect Mail", .error), ("Connect Mail", .done), ("Read inbox", .done)], running: false)
        try expectEqual(rows, [.init(words: "Connect Mail", status: .done, tries: 3), .init(words: "Read inbox", status: .done, tries: 1)])
        // A step that worked and then runs again is a new row.
        try expectEqual(WorkRows.rows([("Read", .done), ("Read", .done)], running: false).map(\.tries), [1, 1])
    },
    Test("while it runs, a failure shows as it ended; once it ends, it's left out if something worked, and kept when nothing did") {
        let mixed: [(words: String, status: WorkRows.Status)] = [("Connect", .error), ("Look up", .done)]
        try expectEqual(WorkRows.rows(mixed, running: false).map(\.words), ["Look up"])
        let failed: [(words: String, status: WorkRows.Status)] = [("Connect", .error)]
        try expectEqual(WorkRows.rows(failed, running: false).map(\.status), [.error])
        try expectEqual(WorkRows.rows(failed, running: true).map(\.status), [.error])
        try expectEqual(WorkRows.rows(mixed, running: true).map(\.status), [.error, .done])
        // Not made, and not tried again: it stays, and it isn't a failure.
        try expectEqual(WorkRows.rows([("Choose the tools", .notMade), ("Look up", .done)], running: false).map(\.status), [.notMade, .done])
    },
    Test("a message's work and the live steps are folded the same way; the step at work is no row") {
        let work = Thread.Work(ms: 9000, steps: [.init(words: "Connect", failed: true, why: "no", notMade: false),
                                                 .init(words: "Connect", failed: false, why: nil, notMade: false)])
        try expectEqual(work.rows, [.init(words: "Connect", status: .done, tries: 2)])
        var live = LiveAnswer()
        _ = live.take(.activity(words: "Connect…", call: "c1"))
        _ = live.take(.step(call: "c1", status: "error", why: "no"))
        _ = live.take(.activity(words: "Connect…", call: "c2"))
        // The failed try shows while it works on, in the failure colour; the step at work is no row.
        try expectEqual(live.rows, [.init(words: "Connect", status: .error, tries: 1)])
        _ = live.take(.step(call: "c2", status: "done", why: nil))
        _ = live.take(.activity(words: "Read…", call: "c3"))
        try expectEqual(live.rows, [.init(words: "Connect", status: .done, tries: 2)])
    },
    Test("a day starts at the first item with a time, and at the first on a later day than the last one before it with a time") {
        let json = #"""
        {"items":[
          {"type":"message","message":{"id":"m0","from":"taf","text":"no time"}},
          {"type":"message","message":{"id":"m1","at":"2026-12-13T21:00:00Z","from":"owner","text":"a"}},
          {"type":"message","message":{"id":"m2","at":"2026-12-13T21:40:00Z","from":"taf","text":"b"}},
          {"type":"message","message":{"id":"m3","from":"owner","text":"c"}},
          {"type":"message","message":{"id":"m4","at":"2026-12-14T08:00:00Z","from":"owner","text":"d"}},
          {"type":"message","message":{"id":"m5","at":"2026-12-14T09:00:00Z","from":"taf","text":"e"}}
        ]}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        try expectEqual((0..<7).map { page.startsDay(at: $0, calendar: calendar) }, [false, true, false, false, true, false, false])
        // A day's first item left out (an answer folded onto its card): the header moves to the next item drawn that day.
        let shown: (Thread.Item) -> Bool = { item in if case .message(let m, _) = item { return m.id != "m4" }; return true }
        try expectEqual((0..<7).map { page.startsDay(at: $0, calendar: calendar, shown: shown) }, [false, true, false, false, false, true, false])
        // The same chat in the account's other zone: in Tokyo, 21:00Z on the 13th is already the 14th, so m1 to m5 are one
        // day and m4 starts none.
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        try expectEqual((0..<7).map { page.startsDay(at: $0, calendar: tokyo) }, [false, true, false, false, false, false, false])
    },
    Test("the running list is read beside the thread: kinds, states, the account's own names, more; a bad row is left out") {
        let json = #"""
        {"items":[],"more":3,"handling":[
          {"item":"c1","kind":"case","state":"waiting_on_you","line":"Needs you","since":"2026-12-14T21:00:00.123Z","door":"Email","from":"a writer@example"},
          {"item":"r1","kind":"run","state":"waiting_on_you","line":"Needs you","door":"never on a run"},
          {"item":"r2","kind":"run","state":"working","line":"Working on it"},
          {"item":"c2","kind":"case","state":"something_new","line":"Odd"},
          {"kind":"case","state":"working","line":"No id"},
          {"item":"x","kind":"note","state":"working","line":"Unknown kind"},
          {"item":"c3","kind":"case","state":"working"},
          {"item":"c4","kind":"case","state":"working","line":"\u200F\u202E"},
          {"item":"c5","kind":"case","state":"working","line":"Wor\u202Eking","door":"E\u200Bmail"},
          7
        ]}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
        guard let handling = page.handling else { try expect(false, "the served list is read"); return }
        try expectEqual(handling.rows.map(\.item), ["c1", "r1", "r2", "c2", "c5"])
        // Served words are drawn as written, less the marks tafs cloud drops from names: a line of marks only is no line.
        try expectEqual(handling.rows[4].line, "Working")
        try expectEqual(handling.rows[4].door, "Email")
        try expectEqual(handling.more, 3)
        try expectEqual(handling.rows[0].door, "Email")
        try expectEqual(handling.rows[0].since, Record.time("2026-12-14T21:00:00.123Z"))
        try expect(handling.rows[0].since != nil, "since is read, with its fraction")
        try expect(handling.rows[1].door == nil, "a run row has no door, even when one is served")
        try expect(handling.rows[2].door == nil, "a case-less row has no door")
        try expect(handling.rows[3].state == .other, "an unknown state still draws its served line")
        // Absent: no block at all, never an empty one.
        let bare = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[]}"#.utf8))
        try expect(bare.handling == nil, "no handling served, none read")
        // A list that isn't a list is no list, never a failed chat.
        let odd = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"items":[],"handling":"no"}"#.utf8))
        try expect(odd.handling == nil, "an unreadable list is none")
    },
    Test("a sign-in card carries its app, its note, and tafs cloud's words for its yes and no") {
        let json = #"{"items":[{"type":"card","card":{"key":"k","component":{"id":"s","type":"sign_in","waits":"owner","service":"Sheets","note":"The vendor's page opens.","yes":"Sign in","no":"Not now"}}}]}"#
        guard case .card(let card, _) = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).items[0] else { throw Failure(description: "no card") }
        try expectEqual([card.service, card.note, card.yes, card.no], ["Sheets", "The vendor's page opens.", "Sign in", "Not now"])
    },
    Test("a run's end is said in the thread only while no run failed and none is at work; working is a flag or the run at work") {
        func page(_ json: String) throws -> Thread.Page { try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)) }
        let said = #"{"run":"r1","words":"Ended at 11:23 · 1 action's outcome isn't known"}"#
        let ended = try page(#"{"items":[],"working":null,"ended":"# + said + "}")
        try expectEqual(ended.ended, Thread.Page.Ended(run: "r1", words: "Ended at 11:23 · 1 action's outcome isn't known"))
        try expect(try page(#"{"items":[],"working":{"session":"s","run":"r2"},"ended":"# + said + "}").ended == nil, "at work: no end line")
        try expect(try page(#"{"items":[],"failed":{"run":"r1","words":"No answer"},"ended":"# + said + "}").ended == nil, "a failed run: no end line")
        try expect(try page(#"{"items":[],"failed":null,"ended":"# + said + "}").ended != nil, "a null failed is none")
        try expect(try page(#"{"items":[],"ended":{"run":"r1"}}"#).ended == nil, "no words: nothing drawn")
        try expect(try page(#"{"items":[],"ended":{"words":"Ended at 11:23"}}"#).ended == nil, "no run: nothing drawn")
        try expect(try page(#"{"items":[],"ended":"done"}"#).ended == nil, "an end of another shape is none, never a failed chat")
        try expect(try page(#"{"items":[]}"#).ended == nil, "a tafs cloud of before it: none")
        // Words drawn as served, less the marks tafs cloud drops from names.
        try expectEqual(try page(#"{"items":[],"ended":{"run":"r1","words":"Ended\u202E here"}}"#).ended?.words, "Ended here")
        // working: Coach's flag, or a taf's run at work, or null.
        try expect(try page(#"{"items":[],"working":true}"#).working, "the flag")
        try expect(!(try page(#"{"items":[],"working":false}"#).working), "the flag, off")
        try expect(try page(#"{"items":[],"working":{"session":"s","run":"r2"}}"#).working, "a taf's run at work")
        try expect(!(try page(#"{"items":[],"working":null}"#).working), "null: not at work")
        try expect(!(try page(#"{"items":[]}"#).working), "absent: not at work")
    },
    Test("a run that failed with nothing to tell it says so in the chat, in tafs cloud's words, and only while nothing is at work") {
        func page(_ json: String) throws -> Thread.Page { try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)) }
        let failed = #"{"run":"r1","code":"ai_unavailable","words":"Your taf stopped before it could answer. It used none of your credits."}"#
        try expectEqual(try page(#"{"items":[],"working":null,"failed":"# + failed + "}").failed,
                        Thread.Page.Ended(run: "r1", words: "Your taf stopped before it could answer. It used none of your credits."))
        try expect(try page(#"{"items":[],"working":{"session":"s","run":"r2"},"failed":"# + failed + "}").failed == nil, "at work: no failed line")
        try expect(try page(#"{"items":[],"failed":null}"#).failed == nil, "a null failed is none")
        try expect(try page(#"{"items":[],"failed":{"run":"r1"}}"#).failed == nil, "no words: nothing drawn")
        try expect(try page(#"{"items":[],"failed":"stopped"}"#).failed == nil, "another shape is none")
        try expect(try page(#"{"items":[]}"#).failed == nil, "a tafs cloud of before it: none")
    },
]
