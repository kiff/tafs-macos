import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let setupAnswer = #"{"setup":{"id":"taf-coach","name":"Coach","job":"setup","status":"active","next_run":null,"last_run":null},"tools":{"state":"given"}}"#
/// Coach has no chats listed yet: it reads its thread as before.
let noChats = #"{"chats":[]}"#
let threadAnswer = #"""
{"messages":[],"components":[],"working":true,"items":[
  {"type":"message","message":{"id":"m1","at":"2026-11-14T18:00:00.000Z","from":"owner","kind":"message","text":"Connect Qonto for my refunds taf","session":"s1"}},
  {"type":"message","message":{"id":"m2","at":"2026-11-14T18:00:20Z","from":"taf","kind":"message","text":"I can connect Qonto. **Approve** its Card to go on.","session":"s1"}},
  {"type":"card","card":{"key":"s1:confirm-1","component":{"id":"confirm-1","type":"confirm","waits":"owner"}}},
  {"type":"card","card":{"key":"s1:result-1","component":{"id":"result-1","type":"result","waits":"service"}}},
  {"type":"held","held":{"exception":"exc_1","run":"r1","session":"s1","at":"2026-11-14T18:01:00Z"}},
  {"type":"drive","drive":{"id":"d1"}},
  {"type":"message","message":{"from":"taf"}},
  "noise"
]}
"""#

private func cloud(_ answers: [(Int, String)]) -> (CloudClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (CloudClient(transport: transport, session: session), transport)
}

let coachThreadTests: [Test] = [
    Test("a rules notice's Card line or rule title of only B2i's blank characters is no row and no heading; inside words they stay") {
        try expectEqual(Thread.Card.served("\u{3164}"), nil)
        try expectEqual(Thread.Card.served(" \u{2800} "), nil)
        try expectEqual(Thread.Card.served("\u{115F}\u{1160}"), nil)
        try expectEqual(Thread.Card.served("Refunds up to 50 EUR"), "Refunds up to 50 EUR")
        try expectEqual(Thread.Card.served("Hi \u{2764}\u{FE0F}"), "Hi \u{2764}\u{FE0F}")
    },
    Test("a taf's run at work and what the person wrote while it worked are read as tafs cloud keeps them; a broken part is none") {
        let json = #"""
        {"working":{"session":"s1","run":"run-7"},"items":[],
         "steering":{"untaken":[{"text":"Use the blue one","at":"2026-12-16T17:00:00Z"},{"text":" "}],
                     "held":{"text":"And add a note","at":"2026-12-16T17:01:00Z"},
                     "not_sent":[{"text":"Cheaper too","at":"2026-12-16T16:59:00Z","why":"You stopped it before it read this."},{"text":"no why"}]}}
        """#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
        try expect(page.working)
        try expectEqual(page.workingRun, "run-7")
        try expectEqual(page.steering?.untaken.map(\.text), ["Use the blue one"])
        try expectEqual(page.steering?.held?.text, "And add a note")
        try expectEqual(page.steering?.notSent.map(\.why), ["You stopped it before it read this."])
        let coach = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":true,"items":[],"steering":{"untaken":"x"}}"#.utf8))
        try expect(coach.working && coach.workingRun == nil, "Coach's flag names no run")
        try expect(coach.steering == nil, "nothing readable is no steering, and the thread still reads")
    },
    Test("a message written while the taf works is one POST …/steer with hold, and what tafs cloud kept is read", awaiting: {
        let (cloud, transport) = cloud([(200, #"{"run":"run-7","status":"RUNNING"}"#), (202, #"{"held":{"text":"And add a note","at":"t"}}"#)])
        let taken = try await cloud.steer("taf 1", run: "run-7", text: "Use the blue one")
        try expectEqual(taken, .taken(status: "RUNNING"))
        let sent = try JSONSerialization.jsonObject(with: transport.sent[0].body) as? [String: Any]
        try expectEqual(transport.sent[0].method, "POST")
        try expectEqual(transport.sent[0].path, "/v1/tafs/taf%201/steer")
        try expectEqual(sent?["run"] as? String, "run-7")
        try expectEqual(sent?["hold"] as? Bool, true)
        let kept = try await cloud.steer("taf 1", run: "run-7", text: "And add a note")
        try expectEqual(kept, .kept(sentRun: nil, held: Thread.Page.Steering.Line(text: "And add a note", at: "t")))
        try expect(transport.sent.count == 2, "each sent once")
    }),
    Test("a chat that follows a quiet one starts with tafs cloud's continued line: a divider as sent, never the taf's answer") {
        let json = #"""
        {"items":[
          {"type":"message","message":{"at":"2026-11-30T20:40:00Z","from":"taf","kind":"continued","text":" Earlier messages carried over: the taf has your last messages above. ","session":"s2","counted":"x","delivered":"y","refused":{"words":"z","next":"w"}}},
          {"type":"message","message":{"from":"owner","kind":"message","text":"Buy again","session":"s2"}}
        ]}
        """#
        let messages: [Thread.Message] = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).items.compactMap {
            if case .message(let m, _) = $0 { return m } else { return nil }
        }
        try expectEqual(messages.count, 2)
        try expect(messages[0].isContinued, "the continued line")
        try expect(!messages[0].isNote, "not a kickoff")
        try expectEqual(messages[0].session, "s2")
        // Not the taf's words: no run lines, no refused lines, and it can't be reported as an answer.
        try expectEqual(messages[0].runLines.above, nil)
        try expectEqual(messages[0].runLines.under, nil)
        try expectEqual(messages[0].refusedLines, nil)
        try expectEqual(AnswerReport.can(Thread.Message(id: "m1", at: nil, from: "taf", kind: "continued", text: "Earlier messages carried over")), false)
        try expect(!messages[1].isContinued, "a message is a message")
    },
    Test("a door card (Coach's taf_door_api, served as type door) is read with its taf and its draft, as the iPad's SetupComponent; without either it's no door") {
        let page = { (component: String) in
            try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[{"type":"card","card":{"key":"s1#door-1","session":"s1","component":\#(component)}}]}"#.utf8))
        }
        let door = { (p: Thread.Page) -> (String, String)? in
            for item in p.items { if case .card(let card, _) = item, let d = card.door { return (d.taf, d.draft) } }
            return nil
        }
        let read = try page(#"{"type":"door","id":"door-1","taf_id":"taf-1","draft_id":"dd-1"}"#)
        try expect(door(read).map { $0 == ("taf-1", "dd-1") } == true, "its taf and draft, as tafs cloud serves it (handler.ts: show {type: door})")
        try expect(door(try page(#"{"type":"door","id":"door-1","taf_id":"taf-1"}"#)) == nil, "no draft, no door")
        try expect(door(try page(#"{"type":"notice","id":"n","taf_id":"taf-1","draft_id":"dd-1"}"#)) == nil, "another kind is no door")
        try expect(door(try page(#"{"type":"taf_door_api","id":"door-1","taf_id":"taf-1","draft_id":"dd-1"}"#)) == nil, "the tool's name is no card kind")
    },
    Test("Coach's dial draft is read with its taf and version, and stands live, waiting, replaced or being read, as the iPad's") {
        let card = { (component: String) -> Thread.Card? in
            let p = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[{"type":"card","card":{"key":"s1#k","session":"s1","component":\#(component)}}]}"#.utf8))
            for item in p.items { if case .card(let c, _) = item { return c } }
            return nil
        }
        let knob = try card(#"{"type":"knob","id":"k","taf_id":"taf-1","version":4}"#)
        try expect(knob?.knobDraft.map { $0 == ("taf-1", 4) } == true, "its taf and version")
        try expect(knob?.drawsAsChoice != true, "drawn as its own card, never as words")
        try expect(try card(#"{"type":"knob","id":"k","taf_id":"taf-1"}"#)?.knobDraft == nil, "no version, no draft")
        try expect(try card(#"{"type":"notice","id":"k","taf_id":"taf-1","version":4}"#)?.knobDraft == nil, "another kind")
        try expect(Knob.draftState(nil, version: 4) == .reading)
        try expect(Knob.draftState(Knob(version: 4), version: 4) == .live)
        try expect(Knob.draftState(Knob(version: 5), version: 4) == .live, "a later live version holds it")
        var waiting = Knob(version: 3); waiting.pending = Knob.Pending(version: 4, changes: 1)
        try expect(Knob.draftState(waiting, version: 4) == .waiting(waiting))
        var other = Knob(version: 3); other.pending = Knob.Pending(version: 5, changes: 1)
        try expect(Knob.draftState(other, version: 4) == .replaced, "a newer draft replaced it")
    },
    Test("Coach's proposed phone line reads as tafs cloud's card: its words, and the taf whose Setup its button opens, as the iPad's and Android's") {
        let card = { (component: String, answer: String) -> Thread.Card? in
            let p = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[{"type":"card","card":{"key":"s1#p","session":"s1",\#(answer)"component":\#(component)}}]}"#.utf8))
            for item in p.items { if case .card(let c, _) = item { return c } }
            return nil
        }
        let served = #"{"type":"phone_line","id":"phone-line-taf1","taf":{"id":"taf1","name":"Leads"},"last4":"4321","credits":30,"expires":"2026-12-18T10:00:00Z","route":"taf/taf1/setup/starts-when","words":{"title":"A phone line for Leads","line":"A local number, 30 credits a month.","open":"Set it up"}}"#
        let waiting = try card(served, "")
        try expect(waiting?.phoneLine == Thread.Card.PhoneLine(title: "A phone line for Leads", line: "A local number, 30 credits a month.", open: "Set it up", taf: "taf1"),
                   "its words and its taf, read from the route")
        try expect(waiting?.isOtherKind == false, "a kind this app knows, so never \"open it elsewhere\"")
        try expect(waiting?.drawsAsChoice != true, "drawn as its own card, never as a choice")
        let claimed = try card(served.replacingOccurrences(of: #""route":"taf/taf1/setup/starts-when","#, with: ""),
                               #""answer":{"state":"answered","words":"Line claimed"},"#)
        try expect(claimed?.phoneLine?.taf == nil, "answered, tafs cloud sends no route: no button")
        try expect(claimed?.answered == "Line claimed", "tafs cloud's words for what came of it")
        for drop in [#""title":"A phone line for Leads","#, #","line":"A local number, 30 credits a month.""#] {
            let c = try card(served.replacingOccurrences(of: drop, with: ""), "")
            try expect(c != nil && c?.phoneLine == nil, "words that aren't whole draw no card, and the thread still reads")
        }
        try expect(try card(served.replacingOccurrences(of: "A phone line for Leads", with: "  "), "")?.phoneLine == nil, "a blank title is none")
        try expect(try card(served.replacingOccurrences(of: #""words":{"#, with: #""words":"A line","x":{"#), "")?.phoneLine == nil,
                   "words of another shape are none")
        try expect(try card(#"{"type":"notice","id":"n","text":"Hi","words":{"title":"T","line":"L"}}"#, "")?.phoneLine == nil, "another kind is no phone line")
        let bidi = String(Character(Unicode.Scalar(UInt32(0x202E))!))
        try expect(try card(served.replacingOccurrences(of: "A phone line for Leads", with: "A phone line" + bidi + " for Leads"), "")?.phoneLine?.title == "A phone line for Leads",
                   "no direction character")
    },
    Test("a phone line's button opens only the doors step's route, one taf id and nothing after it") {
        typealias P = Thread.Card.PhoneLine
        try expect(P.taf(route: "taf/taf1/setup/starts-when") == "taf1")
        try expect(P.taf(route: " taf/taf1/setup/starts-when\n") == "taf1", "spaces around it")
        for other in ["taf/taf1/setup", "taf/taf1/setup/starts-when/x", "taf//setup/starts-when", "tafs/taf1/setup/starts-when",
                      "taf/taf1/card", "https://example.com/taf/taf1/setup/starts-when", "", nil] as [String?] {
            try expect(P.taf(route: other) == nil, "\(other ?? "nil") opens nothing")
        }
    },
    Test("a card of a kind this app doesn't know is never drawn as a choice; unanswered, it says to open it elsewhere, as the iPad's and Android's") {
        let card = { (component: String, answer: String) -> Thread.Card? in
            let p = try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[{"type":"card","card":{"key":"s1#c","session":"s1",\#(answer)"component":\#(component)}}]}"#.utf8))
            for item in p.items { if case .card(let c, _) = item { return c } }
            return nil
        }
        for kind in ["phone_line", "knob", "hologram"] {
            let c = try card(#"{"type":"\#(kind)","id":"c","title":"Get this number","text":"Words of a card"}"#, "")
            try expect(c?.drawsAsChoice != true, "\(kind) is never drawn as a choice")
        }
        for kind in ["taf_newer_thing", "hologram"] {
            let open = try card(#"{"type":"\#(kind)","id":"c","title":"Get this number"}"#, "")
            try expect(open?.isOtherKind == true, "\(kind), unanswered, says to open it on another device")
            let done = try card(#"{"type":"\#(kind)","id":"c","title":"Get this number"}"#, #""answer":{"state":"answered","words":"Yes"},"#)
            try expect(done?.isOtherKind == false, "\(kind), answered, says nothing more")
        }
        let timed = try card(#"{"type":"hologram","id":"c","expires":"2026-12-17T10:00:00Z"}"#, "")
        try expect(timed?.expires == Date(timeIntervalSince1970: 1_797_501_600), "its answer-by time is read")
        let untimed = try card(#"{"type":"hologram","id":"c","expires":"soon"}"#, "")
        try expect(untimed != nil && untimed?.expires == nil, "a bad time is none, and the card still reads")
        for kind in Thread.Card.known.sorted() + [""] {
            let c = try card(#"{"type":"\#(kind)","id":"c","title":"Words"}"#, "")
            try expect(c?.isOtherKind != true, "\(kind) is a kind this app knows")
        }
        for kind in ["confirm", "ask_owner", "result"] {
            let c = try card(#"{"type":"\#(kind)","id":"c","title":"Words","text":"Words of a card"}"#, "")
            try expect(c?.drawsAsChoice == true, "\(kind) is drawn as what it asks")
        }
    },
    Test("a line typed under a taf's question that waits names it, past the person's own lines and never past the taf's, as the iPad's, and goes on the plain route with answers") {
        let page = { (items: String) in try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[\#(items)]}"#.utf8)) }
        let question = #"{"type":"card","card":{"key":"s_r#q9","session":"s_r","run":"r_t","component":{"id":"q9","type":"ask_owner","text":"Is she staying?"}}}"#
        let open = try page(question)
        guard case .card(let card, _)? = open.items.last else { try expect(false, "the question is read as a card"); return }
        try expectEqual(card.run, "r_t")
        try expectEqual(Thread.openQuestionAbove(open.items), ChatTarget.Answers(run: "r_t", card: "q9"))
        let mine = #"{"type":"message","message":{"id":"m3","at":"2026-11-14T18:03:00Z","from":"owner","kind":"message","text":"Yes","session":"s1"}}"#
        try expectEqual(Thread.openQuestionAbove(try page(question + "," + mine).items), ChatTarget.Answers(run: "r_t", card: "q9"))
        let tafs = #"{"type":"message","message":{"id":"m4","at":"2026-11-14T18:03:00Z","from":"taf","kind":"message","text":"I'll check the other one too.","session":"s1"}}"#
        try expectEqual(Thread.openQuestionAbove(try page(question + "," + tafs + "," + mine).items), nil)
        let held = #"{"type":"held","held":{"exception":"exc_1","run":"r_t","session":"s_r","at":"2026-11-14T18:03:00Z"}}"#
        try expectEqual(Thread.openQuestionAbove(try page(question + "," + held + "," + mine).items), nil)
        let answered = #"{"type":"card","card":{"key":"s_r#q9","session":"s_r","run":"r_t","answer":{"state":"answered","words":"Answered"},"component":{"id":"q9","type":"ask_owner","text":"Is she staying?"}}}"#
        try expectEqual(Thread.openQuestionAbove(try page(answered).items), nil)
        let noRun = #"{"type":"card","card":{"key":"s_r#q9","session":"s_r","component":{"id":"q9","type":"ask_owner","text":"Is she staying?"}}}"#
        try expectEqual(Thread.openQuestionAbove(try page(noRun).items), nil)
        let confirm = #"{"type":"card","card":{"key":"s1#c1","session":"s1","run":"r_t","component":{"id":"c1","type":"confirm","waits":"owner"}}}"#
        try expectEqual(Thread.openQuestionAbove(try page(confirm).items), nil)

        let (client, transport) = cloud([(200, #"{"session":"s_r","new_session":false}"#)])
        _ = try await client.send("Yes, she's staying", to: "taf-1", answers: ChatTarget.Answers(run: "r_t", card: "q9"))
        let body = try JSONSerialization.jsonObject(with: transport.sent[0].body) as? [String: Any]
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf-1/messages")
        try expectEqual(body?["answers"] as? [String: String], ["run": "r_t", "card": "q9"])
        let withFiles = ChatTarget.Message("x", .live, files: [AttachmentRef(id: "f1", kind: "text", mediaType: "text/plain", name: "a.txt", size: 1)], answers: ChatTarget.Answers(run: "r_t", card: "q9"))
        try expect(withFiles.answers == nil, "a line with files carries none")
    },
    Test("an app event card is read with its taf, version and stop, and its stop is the live dial's only; Not now is declined") {
        let page = { (component: String) in
            try JSONDecoder().decode(Thread.Page.self, from: Data(#"{"working":false,"items":[{"type":"card","card":{"key":"s1#ae-1","session":"s1","component":\#(component)}}]}"#.utf8))
        }
        let card = { (p: Thread.Page) -> Thread.Card? in
            for item in p.items { if case .card(let card, _) = item { return card } }
            return nil
        }
        let read = try card(page(#"{"type":"app_event","id":"ae-1","taf_id":"taf-1","version":2,"trigger":"trg_event_1"}"#))
        try expectEqual(read?.appEvent, Thread.Card.AppEvent(taf: "taf-1", version: 2, trigger: "trg_event_1"))
        try expect(try card(page(#"{"type":"app_event","id":"ae-1","taf_id":"taf-1","trigger":"trg_event_1"}"#))?.appEvent == nil, "no version")
        try expect(try card(page(#"{"type":"notice","id":"n","taf_id":"taf-1","version":2,"trigger":"trg_event_1"}"#))?.appEvent == nil, "another kind")
        let dial = { (version: Int, kind: String) in
            try JSONDecoder().decode(Knob.self, from: Data(#"{"version":\#(version),"wakes":[{"id":"trg_event_1","kind":"\#(kind)","label":"New email","words":"When a new email arrives"}]}"#.utf8))
        }
        let event = Thread.Card.AppEvent(taf: "taf-1", version: 2, trigger: "trg_event_1")
        try expectEqual(event.stop(on: try dial(2, "app_event"))?.label, "New email")
        try expect(event.stop(on: try dial(3, "app_event")) == nil, "a newer dial replaced it")
        try expect(event.stop(on: try dial(2, "schedule")) == nil, "only an app event")
        try expect(Thread.Card.AppEvent(taf: "taf-1", version: 2, trigger: "trg_event_9").stop(on: try dial(2, "app_event")) == nil, "no such stop")
    },
    Test("Coach is the account's, or none before it is started, and reading it sends no time zone", awaiting: {
        let (client, transport) = cloud([(200, setupAnswer), (200, #"{"setup":null,"tools":null}"#)])
        let coach = try await client.coach()
        try expectEqual(coach, Coach(id: "taf-coach", name: "Coach"))
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/setup")
        try expectEqual(transport.sent[0].headers["X-Time-Zone"], nil)
        let none = try await client.coach()
        try expectEqual(none, nil)
    }),
    Test("the thread is drawn in tafs cloud's order, and what doesn't read is left out", awaiting: {
        let (client, transport) = cloud([(200, threadAnswer)])
        let page = try await client.thread(of: "taf-coach")
        try expectEqual(transport.sent[0].path, "/v1/tafs/taf-coach/conversation")
        try expectEqual(page.working, true)
        try expectEqual(page.items.count, 6)
        guard case .message(let first, _) = page.items[0], case .message(let second, _) = page.items[1] else { throw Failure(description: "two messages first") }
        try expectEqual(first.fromPerson, true)
        try expectEqual(first.text, "Connect Qonto for my refunds taf")
        try expectEqual(second.fromPerson, false)
        guard case .card(let confirm, _) = page.items[2], case .card(let result, _) = page.items[3] else { throw Failure(description: "two cards") }
        try expectEqual(confirm.key, "s1:confirm-1")
        try expectEqual(confirm.id, "confirm-1")
        try expectEqual(confirm.waitsForPerson, true)
        try expectEqual(result.waits, "service")
        try expectEqual(result.waitsForPerson, false)
        try expectEqual(page.items[4], .held(exception: "exc_1", position: 4))
        try expectEqual(page.items[5], .other(type: "drive", position: 5))
        try expectEqual(page.waitsForPerson, true)
    }),
    Test("a taf's words carry tafs cloud's run lines and a refused connection's lines, as written; none on the person's or a kickoff") {
        let json = #"""
        {"items":[
          {"type":"message","message":{"from":"taf","kind":"message","text":"Done.","delivered":" Sent to Google Sheets · Refunds 2026 ","counted":"From the record: 5 done · 1 refused",
            "refused":{"words":"Coach couldn't connect Shippo yet","why":"  ","next":"Ask Coach to try again."}}},
          {"type":"message","message":{"from":"taf","kind":"message","text":"Nothing new.","delivered":"  ","refused":{"words":" ","next":""}}},
          {"type":"message","message":{"from":"owner","kind":"message","text":"Go","delivered":"x","counted":"y","refused":{"words":"z","next":"w"}}},
          {"type":"message","message":{"from":"taf","kind":"kickoff","text":"Run","counted":"y"}}
        ]}
        """#
        let messages: [Thread.Message] = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).items.compactMap {
            if case .message(let m, _) = $0 { return m } else { return nil }
        }
        try expectEqual(messages.count, 4)
        try expectEqual(messages[0].runLines.above, "Sent to Google Sheets · Refunds 2026")
        try expectEqual(messages[0].runLines.under, "From the record: 5 done · 1 refused")
        try expectEqual(messages[0].refusedLines?.lines, ["Coach couldn't connect Shippo yet", "Ask Coach to try again."])
        try expectEqual(messages[0].refusedLines?.why, nil)
        // Blank lines are none.
        try expectEqual(messages[1].runLines.above, nil)
        try expectEqual(messages[1].refusedLines, nil)
        // The person's message and a run's kickoff carry none, whatever is sent.
        for m in messages[2...] {
            try expectEqual(m.runLines.above, nil)
            try expectEqual(m.runLines.under, nil)
            try expectEqual(m.refusedLines, nil)
        }
    },
    Test("a card is known by its key, never only by the name the model gave it") {
        let both = #"{"items":[{"type":"card","card":{"key":"s2:confirm-1","component":{"id":"confirm-1","waits":"owner"}}},{"type":"card","card":{"key":"s3:confirm-1","component":{"id":"confirm-1"}}}]}"#
        let page = try JSONDecoder().decode(Thread.Page.self, from: Data(both.utf8))
        let keys: [String] = page.items.compactMap { if case .card(let card, _) = $0 { return card.key } else { return nil } }
        try expectEqual(keys, ["s2:confirm-1", "s3:confirm-1"])
    },
    Test("an answer with no ordered list is unreadable, never an empty chat", awaiting: {
        for body in ["{}", #"{"messages":[]}"#, "<html>"] {
            do { _ = try await cloud([(200, body)]).0.thread(of: "t"); throw Failure(description: "\(body) was read") } catch let error as KIFFError { try expectEqual(error, .unreadable) }
        }
        let empty = try await cloud([(200, #"{"items":[]}"#)]).0.thread(of: "t")
        try expectEqual(empty.items.count, 0)
        try expectEqual(empty.waitsForPerson, false)
    }),
    Test("a taf's chat places the Record's outcomes and the door's knocks among its items by time, as the iPad's chatItems") {
        let at = { (s: Int) in Date(timeIntervalSince1970: 1_800_000_000 + TimeInterval(s)) }
        // Items at 10 and 30, one with no time after the first; extras at 5, 20, 20 and 40.
        let placed = TafChatTimeline.placed(items: [at(10), nil, at(30)], extras: [at(40), at(20), at(5), at(20)])
        try expectEqual(placed, [.extra(2), .item(0), .item(1), .extra(1), .extra(3), .item(2), .extra(0)])
        // A tie goes to the thread's own first.
        try expectEqual(TafChatTimeline.placed(items: [at(10)], extras: [at(10)]), [.item(0), .extra(0)])
        // No extras: the thread as it came.
        try expectEqual(TafChatTimeline.placed(items: [at(1), nil], extras: []), [.item(0), .item(1)])
    },
    Test("a taf's chat shows the calls the owner answered, from the Record, since its first message, in the iPad's words") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        func entry(_ kind: String, _ at: String, call: String = "{}") throws -> Record.Entry {
            let json = #"{"id":"e-\#(kind)-\#(at)","at":"\#(at)","kind":"\#(kind)","title":"Refund","detail":"Stripe refused","time":"18:30","taf":{"id":"taf_1","name":"Refunds"},"call":\#(call)}"#
            return try AccountClient.decoder.decode(Record.Entry.self, from: Data(json.utf8))
        }
        let first = ISO8601DateFormatter().date(from: "2026-11-14T17:00:00Z")
        let approved = try entry("approved", "2026-11-14T17:30:00Z")
        let refused = try entry("refused", "2026-11-14T17:31:00Z")
        let done = try entry("done", "2026-11-14T17:32:00Z")
        let notDoneAfterYes = try entry("not_done", "2026-11-14T17:33:00Z", call: #"{"outcome":"allowed","held":true,"answer":{"decision":"approved_once","you":true}}"#)
        let notDoneAlone = try entry("not_done", "2026-11-14T17:34:00Z")
        let before = try entry("approved", "2026-11-14T16:59:00Z")
        let shown = TafChatTimeline.outcomes([approved, refused, done, notDoneAfterYes, notDoneAlone, before], since: first)
        try expectEqual(shown.map(\.id), [approved.id, refused.id, notDoneAfterYes.id])
        // A chat with no message yet shows none.
        try expectEqual(TafChatTimeline.outcomes([approved], since: nil), [])
        try expectEqual(TafChatTimeline.text(refused, words), words("chat.outcome.refused", ["title": "Refund"]))
        try expectEqual(TafChatTimeline.text(notDoneAfterYes, words), words("chat.outcome.not_done", ["title": "Refund", "detail": "Stripe refused"]))
        try expectEqual(TafChatTimeline.text(approved, words), words("chat.outcome.approved_done", ["title": "Refund"]))
        let mine = try entry("approved", "2026-11-14T17:35:00Z", call: #"{"answer":{"decision":"approved_once","you":true}}"#)
        try expectEqual(TafChatTimeline.text(mine, words), words("chat.outcome.approved", ["title": "Refund"]))
        try expectEqual([approved, refused, notDoneAfterYes].map { TafChatTimeline.tone($0.kind) }, [.ok, .dim, .no])
        try expectEqual(TafChatTimeline.mark("sending"), "clock.fill")
    },
]
