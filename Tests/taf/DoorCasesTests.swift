import Foundation

/// A door's cases on the Mac, against tafs cloud's own contract (`contracts/door-case.json` and `door-case-reason.json`):
/// read as served, the buttons only from `actions`, Send and Reply myself always signed, the reason drawn only as the taf's,
/// the list read whole, and the signed body the exact bytes.
private struct CaseContract: Decodable {
    struct Answer: Decodable {
        struct Row: Decodable { let text: String; let textSHA256: String; enum CodingKeys: String, CodingKey { case text, textSHA256 = "text_sha256" } }
        let `case`: DoorCase
        let textSHA256: [Row]
        enum CodingKeys: String, CodingKey { case `case`, textSHA256 = "text_sha256" }
    }
    let answer: Answer
}

private func caseContract() throws -> CaseContract {
    try AccountClient.decoder.decode(CaseContract.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/door-case.json")))
}

/// tafs cloud's list contract (`contracts/door-cases.json`, written by its own tests): the list's rows and each case whole.
private struct CasesContract: Decodable {
    struct Answer: Decodable { let list: DoorCaseList; let cases: [DoorCase] }
    let answer: Answer
}

/// One of tafs cloud's case-row fixtures (`{about, answer}`), read as the row.
private func caseRow(_ file: String) throws -> DoorCaseRow {
    let root = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(file)"))) as? [String: Any]
    let answer = try (root?["answer"]).unwrap("\(file)'s answer")
    return try AccountClient.decoder.decode(DoorCaseRow.self, from: JSONSerialization.data(withJSONObject: answer))
}

let tafDoorCasesTests: [Test] = [
    Test("a line from outside of only B2i's blank characters is none; inside words they stay") {
        try expectEqual(DoorCase.line("\u{3164}"), nil)
        try expectEqual(DoorCase.line(" \u{FFA0} "), nil)
        try expectEqual(DoorCase.line("Ana \u{2764}\u{FE0F}"), "Ana \u{2764}\u{FE0F}")
    },
    Test("a row says what it can no longer show in tafs cloud's own sentence: a knock gone (Close only), messages cut, a reply unsaved") {
        let gone = try caseRow("door-case-knock-gone.json")
        try expectEqual(gone.notes, [try gone.knockGoneLine.unwrap("the knock's line")])
        try expectEqual(gone.actions.map(\.id), ["close"])
        let cut = try caseRow("door-case-messages-cut.json")
        try expectEqual(cut.notes, [try cut.messagesCutLine.unwrap("the cut line")])
        let unsaved = try caseRow("door-case-unrecorded.json")
        try expectEqual(unsaved.notes, [try unsaved.unrecordedLine.unwrap("the unrecorded line")])
        // A row with none of them has no notes, and nothing is worded here.
        try expectEqual(try AccountClient.decoder.decode(DoorCaseRow.self, from: Data(#"{"id":"c","door":"email","from":"a@b.c","status":"handled","at":"2026-10-24T09:00:00.000Z"}"#.utf8)).notes, [])
    },
    Test("tafs cloud's list contract reads: the rows (an open draft, an archived one) and each case (a reply with no id, a no_app draft)") {
        let c = try AccountClient.decoder.decode(CasesContract.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/door-cases.json"))).answer
        try expectEqual(c.list.cases.count, 2)
        let open = try c.list.cases.first { $0.status == "waiting_on_you" }.unwrap("the open row")
        try expectEqual(open.proposal, "draft")
        try expect(open.messages > 0, "the row counts its messages")
        let archived = try c.list.cases.first { $0.status == "closed" }.unwrap("the archived row")
        try expectEqual(archived.closed?.how, "archive")
        try expect(archived.closed?.undoUntil != nil, "undo until")
        try expect(c.cases.contains { $0.messages.contains { $0.dir == "out" && $0.id == nil } }, "a reply sent has no id")
        let noApp = try c.cases.first { $0.proposal?.cantDo == "no_app" }.unwrap("the no_app case")
        try expect(noApp.proposal?.draft != nil, "the reply the taf drafted")
        try expect(noApp.actions.contains { $0.id == "connect_app" }, "Connect an app offered")
        try expectEqual(noApp.actions.filter(\.isSigned).map(\.id), ["send", "reply_myself"])
    },
    Test("a case reads as tafs cloud serves it, its buttons only from actions, Send and Reply myself always signed") {
        let c = try caseContract().answer.case
        try expectEqual(c.status, "waiting_on_you")
        try expectEqual(c.who, "Ben")
        try expectEqual(c.proposal?.kind, "draft")
        try expectEqual(c.proposal?.draft?.to, c.from)
        try expectEqual(c.actions.map(\.id), ["send", "edit", "reply_myself", "close"])
        try expectEqual(c.actions.filter(\.isSigned).map(\.id), ["send", "reply_myself"])
        try expect(!(c.actions.first?.prompt ?? "").isEmpty, "a signed action carries tafs cloud's prompt")
        try expect(DoorCase.Action(id: "reply_myself", label: "Reply myself", signed: false).isSigned, "a send is signed whatever the mark")
        try expect(!DoorCase.Action(id: "close", label: "Close").isSigned, "Close isn't")
    },
    Test("one case reads bare, and the list reads whole: a row that doesn't read fails it, never vanishes") {
        let bare = #"{"id":"c1","door":"email","from":"a@b.example","status":"handled","at":"2026-10-24T09:00:00.000Z","messages":[],"actions":[]}"#
        try expectEqual(try AccountClient.decoder.decode(DoorCase.self, from: Data(bare.utf8)).id, "c1")
        let row = #"{"id":"c1","door":"email","from":"a@b.example","status":"handled","at":"2026-10-24T09:00:00.000Z","messages":2,"actions":[]}"#
        try expect((try? AccountClient.decoder.decode(DoorCaseList.self, from: Data(#"{"cases":[\#(row),{"id":"bad"}]}"#.utf8))) == nil, "one unreadable row fails the list")
        try expectEqual(try AccountClient.decoder.decode(DoorCaseList.self, from: Data(#"{"cases":[]}"#.utf8)).cases, [])
    },
    Test("the list's rows and a case read as tafs cloud's cases.ts serves them: the row's proposal a kind and its messages a count, closed a record, a reply sent with no id, lists left out empty") {
        // A row (rowOf): the proposal's kind, the messages counted, closed as {at, how, undo_until}.
        let list = #"{"cases":[{"id":"c1","door":"email","app":"gmail","label":"Gmail","from":"ben@example.com","name":"Ben","status":"waiting_on_you","proposal":"draft","at":"2026-12-06T01:00:00.000Z","messages":3,"actions":[{"id":"send","label":"Send","signed":true,"prompt":"Send to Ben?"},{"id":"close","label":"Close"}]},{"id":"c2","door":"email","app":"gmail","label":"Gmail","from":"ann@example.com","status":"closed","closed":{"at":"2026-12-05T10:00:00.000Z","how":"archive","undo_until":"2027-01-04T10:00:00.000Z"},"at":"2026-12-05T09:00:00.000Z","messages":1,"actions":[{"id":"undo","label":"Undo"}]}]}"#
        let rows = try AccountClient.decoder.decode(DoorCaseList.self, from: Data(list.utf8)).cases
        try expectEqual(rows.map(\.id), ["c1", "c2"])
        try expectEqual(rows[0].proposal, "draft")
        try expectEqual(rows[0].messages, 3)
        try expectEqual(rows[0].who, "Ben")
        try expectEqual(rows[1].closed, DoorCase.Closed(at: "2026-12-05T10:00:00.000Z", how: "archive", undoUntil: "2027-01-04T10:00:00.000Z"))
        // One case (doorCaseView): a reply sent has no id; a writer the taf couldn't answer names why in a word.
        let one = #"{"id":"c3","door":"email","app":"gmail","from":"cy@example.com","status":"waiting_on_you","proposal":{"kind":"needs_you","cant_do":"no_app","needs":["calendar"]},"closed":{"at":"2026-12-05T10:00:00.000Z","how":"close"},"at":"2026-12-06T01:00:00.000Z","messages":[{"id":"m1","dir":"in","from":"cy@example.com","to":"desk@example.com","attachments":0,"proof":"pass","at":"2026-12-06T00:00:00.000Z"},{"dir":"out","from":"desk@example.com","to":"cy@example.com","text":"On it.","attachments":0,"by":"owner","at":"2026-12-06T00:30:00.000Z"}],"actions":[{"id":"connect_app","label":"Connect"}]}"#
        let c = try AccountClient.decoder.decode(DoorCase.self, from: Data(one.utf8))
        try expectEqual(c.messages.map(\.id), ["m1", nil])
        try expectEqual(c.messages.last?.by, "owner")
        try expectEqual(c.proposal?.cantDo, "no_app")
        try expectEqual(c.proposal?.needs, ["calendar"])
        try expectEqual(c.closed?.how, "close")
        // Lists tafs cloud leaves out are empty, never a failed read.
        let lean = try AccountClient.decoder.decode(DoorCase.self, from: Data(#"{"id":"c4","door":"email","from":"a@b.example","status":"working","at":"2026-12-06T01:00:00.000Z"}"#.utf8))
        try expectEqual(lean.messages, [])
        try expectEqual(lean.actions, [])
        try expectEqual(try AccountClient.decoder.decode(DoorCaseList.self, from: Data("{}".utf8)).cases, [])
    },
    Test("only the offered buttons this build takes are drawn: a signed one with tafs cloud's prompt, Edit beside Send; attachments by name") {
        typealias A = DoorCase.Action
        var c = DoorCase(id: "c1", door: "email", from: "a@b.example", status: "waiting_on_you", at: "2026-12-06T01:00:00.000Z")
        c.actions = [A(id: "send", label: "Send", signed: true, prompt: "Send to A?"), A(id: "edit", label: "Edit"),
                     A(id: "reply_myself", label: "Reply myself", signed: true), A(id: "later", label: "Later"),
                     A(id: "close", label: " "), A(id: "archive", label: "Archive")]
        try expectEqual(c.drawnActions.map(\.id), ["send", "edit", "archive"])
        c.actions = [A(id: "edit", label: "Edit"), A(id: "close", label: "Close")]
        try expectEqual(c.drawnActions.map(\.id), ["close"])
        // A prompt or a label that draws nothing is blank: nothing is signed under it, and it isn't drawn.
        c.actions = [A(id: "send", label: "Send", signed: true, prompt: "\u{200B}"), A(id: "archive", label: "\u{2060}\u{FEFF}"), A(id: "close", label: "Close")]
        try expectEqual(c.drawnActions.map(\.id), ["close"])
        // A known action tafs cloud marks signed, with no signed act here, isn't drawn: never a button that sends nothing.
        c.actions = [A(id: "close", label: "Close", signed: true, prompt: "Close it?"), A(id: "archive", label: "Archive")]
        try expectEqual(c.drawnActions.map(\.id), ["archive"])
        let m = try AccountClient.decoder.decode(DoorCase.Message.self, from: Data(#"{"dir":"in","from":"a@b.example","attachments":2,"attachment_names":["invoice.pdf","photo.jpg"],"at":"2026-12-06T00:00:00.000Z"}"#.utf8))
        try expectEqual(m.attachmentNames, ["invoice.pdf", "photo.jpg"])
    },
    Test("Send's signed act only for a draft drawn as served (one character changed signs nothing); the unsigned path refuses a send; a blank name isn't a name", awaiting: {
        let text = "Hi Cara, we'll come back to you."
        let sha = { (s: String) in s == text ? "H" : "E:" + s }
        var c = DoorCase(id: "c1", door: "email", from: "cara@shop.example", status: "waiting_on_you", at: "2026-12-06T01:00:00.000Z")
        c.proposal = DoorCase.Proposal(kind: "draft", draft: DoorCase.Draft(to: "cara@shop.example", subject: "Re: Order 88", text: text, textSHA256: "H"))
        let asDrawn = try c.sendAct(taf: "taf_1", edited: nil, hash: sha).unwrap("Send as drawn")
        try expectEqual(String(decoding: asDrawn.body, as: UTF8.self), #"{"action":"send","text_sha256":"H"}"#)
        let edited = try c.sendAct(taf: "taf_1", edited: text + "!", hash: sha).unwrap("Send edited")
        try expect(String(decoding: edited.body, as: UTF8.self).contains(#""text":"#), "the edit's text goes with its own hash")
        c.proposal?.draft = DoorCase.Draft(to: "cara@shop.example", subject: "Re: Order 88", text: text + ".", textSHA256: "H")
        try expect(c.sendAct(taf: "taf_1", edited: nil, hash: sha) == nil, "one character changed: nothing signed")
        let transport = CannedTransport([(200, "{}")])
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        for signed in ["send", "reply_myself"] {
            do {
                try await CloudClient(transport: transport, session: session).caseAction("taf_1", case: "c1", action: signed)
                try expect(false, "\(signed) went unsigned")
            } catch is CaseActionUnsigned {}
        }
        try expect(transport.sent.isEmpty, "nothing was sent")
        var named = DoorCase(id: "c2", door: "email", from: "a@b.example", status: "handled", at: "2026-12-06T01:00:00.000Z")
        named.name = "   "
        try expectEqual(named.who, "a@b.example")
    }),
    Test("a held draft's reasons come above Send; one that can't be read is said so, and Send stays") {
        func view(_ concerns: String) throws -> DoorCase {
            let json = #"{"id":"c1","door":"email","from":"ben@partner.example","status":"waiting_on_you","at":"2026-12-06T10:00:00.000Z","proposal":{"kind":"draft","draft":{"to":"ben@partner.example","subject":"Re: Order 4471","text":"Hi","text_sha256":"h"}"# + concerns + #"},"actions":[{"id":"send","label":"Send","signed":true,"prompt":"Send to Ben?"},{"id":"edit","label":"Edit"},{"id":"close","label":"Close"}]}"#
            return try AccountClient.decoder.decode(DoorCase.self, from: Data(json.utf8))
        }
        let read = try view(#","concerns":["It links a site this door doesn't allow (kiff-login.example)."]"#)
        try expectEqual(read.proposal?.concerns, ["It links a site this door doesn't allow (kiff-login.example)."])
        try expectEqual(read.drawnActions.map(\.id), ["send", "edit", "close"])
        for bad in [#","concerns":"a link""#, #","concerns":["ok"," "]"#, #","concerns":[7]"#] {
            let held = try view(bad)
            try expect(held.proposal?.concernsUnread == true, bad)
            try expectEqual(held.drawnActions.map(\.id), ["send", "edit", "close"])
        }
        try expectEqual(try view("").drawnActions.map(\.id), ["send", "edit", "close"])
    },
    Test("the reason is drawn only as the taf's, with a label and a text; every served reason is one plain line") {
        try expect(DoorCase.Reason(by: "taf", label: "Note from Refunds", text: "Charged twice.").shown, "the taf's")
        try expect(!DoorCase.Reason(by: "someone", label: "Note", text: "Hi").shown, "not the taf's")
        try expect(!DoorCase.Reason(by: "taf", label: " ", text: "Hi").shown, "a blank label")
        struct Rows: Decodable { struct Row: Decodable { let text: String }; let answer: [Row] }
        let rows = try JSONDecoder().decode(Rows.self, from: Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/door-case-reason.json")))
        for row in rows.answer {
            try expect(!row.text.contains("\n"), row.text)
            try expect(DoorCase.Reason(by: "taf", label: "Note", text: row.text).shown, row.text)
        }
    },
    Test("Send is only for a draft drawn as served: the hash of the text drawn must be tafs cloud's") {
        let draft = try caseContract().answer.case.proposal?.draft
        try expect(draft?.drawnAsServed { _ in draft?.textSHA256 ?? "" } == true, "the same hash: drawn as served")
        try expect(draft?.drawnAsServed { _ in "other" } == false, "another hash: nothing is signed")
    },
    Test("a signed case action is the key's exact bytes; an unsigned one is a plain POST with no assertion", awaiting: {
        let hash = String(repeating: "a", count: 64)
        let send = KeyAct.caseAction(taf: "taf_1", case: "c1", action: "send", text: nil, textSHA256: hash)
        try expectEqual(send.method + " " + send.path, "POST /v1/tafs/taf_1/cases/c1/actions")
        try expectEqual(String(decoding: send.body, as: UTF8.self), #"{"action":"send","text_sha256":"\#(hash)"}"#)
        let own = KeyAct.caseAction(taf: "taf_1", case: "c1", action: "reply_myself", text: "Thanks/ok", textSHA256: hash)
        try expectEqual(String(decoding: own.body, as: UTF8.self), #"{"action":"reply_myself","text":"Thanks/ok","text_sha256":"\#(hash)"}"#)
        let transport = CannedTransport([(200, "{}")])
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        try await CloudClient(transport: transport, session: session).caseAction("taf_1", case: "c1", action: "do_it", say: "Refund it")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf_1/cases/c1/actions")
        try expectEqual(String(decoding: transport.sent[0].body ?? Data(), as: UTF8.self), #"{"action":"do_it","say":"Refund it"}"#)
        try expect(transport.sent[0].headers[Passkeys.headerName] == nil, "no assertion: nothing is approved")
    }),
    Test("a held reply is set aside from Needs you: the door light's run and words, one unsigned POST that sends nothing, and knocks are no row", awaiting: {
        func light(_ json: String) throws -> TafDoors.Light { try JSONDecoder().decode(TafDoors.Light.self, from: Data(json.utf8)) }
        let held = try light(#"{"app":"email","knocks":2,"replies":1,"reply_line":"A reply to Ben waits for you","reply_run":"run_9","reply_set_aside":"Set aside"}"#)
        try expectEqual(held.replyRun, "run_9")
        try expectEqual(held.replySetAside, "Set aside")
        let reply = try TafDoors.heldReplies([held]).aside.unwrap("the reply to set aside")
        try expectEqual(reply.run, "run_9")
        try expectEqual(reply.words, "Set aside")
        // No run, or no words, is no button: the row stays as it was.
        try expect(TafDoors.heldReplies([try light(#"{"app":"email","replies":1,"reply_set_aside":"Set aside"}"#)]).aside == nil, "no run")
        try expect(TafDoors.heldReplies([try light(#"{"app":"email","replies":1,"reply_run":"run_9"}"#)]).aside == nil, "no words")
        try expect(TafDoors.heldReplies([try light(#"{"app":"email","replies":1,"reply_run":"run_9","reply_set_aside":"  "}"#)]).aside == nil, "blank words")
        // Needs you lists a taf for its held replies only: a knock waits on nothing of the owner's.
        try expect(TafDoors.waitsInNeedsYou([held]), "a held reply waits")
        try expect(!TafDoors.waitsInNeedsYou([try light(#"{"app":"email","knocks":3,"replies":0}"#)]), "knocks alone don't")
        let transport = CannedTransport([(200, "{}")])
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        try await CloudClient(transport: transport, session: session).setAsideReply("taf 1", run: "run/9")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf%201/doors/replies/run%2F9")
        try expectEqual(String(decoding: transport.sent[0].body ?? Data(), as: UTF8.self), #"{"action":"set_aside"}"#)
        try expect(transport.sent[0].headers[Passkeys.headerName] == nil, "nothing is approved or sent")
    }),
    Test("tafs cloud's covered items (contracts/doors-covered.json): a knock, held reply and writer each read with its case, every one a case the list names") {
        let file = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/doors-covered.json"))
        let answer = try ((JSONSerialization.jsonObject(with: file) as? [String: Any])?["answer"] as? [String: Any]).unwrap("the answer")
        let cases = try (answer["cases"] as? [String]).unwrap("the cases' ids")
        // The contract keeps each item's case and a few words; the fields an item always has are filled in to read it as one.
        func items<T: Decodable>(_ key: String, _ type: T.Type, _ fill: [String: Any]) throws -> [(T, String)] {
            let rows = try (answer[key] as? [[String: Any]]).unwrap(key)
            try expect(!rows.isEmpty, "the contract has a \(key) item")
            return try rows.map { row in
                let body = row.merging(fill) { kept, _ in kept }
                let read = try AccountClient.decoder.decode(T.self, from: JSONSerialization.data(withJSONObject: body))
                return (read, try (row["case"] as? String).unwrap("\(key)'s case"))
            }
        }
        for (knock, id) in try items("knocks", TafDoors.Knock.self, ["id": "k1", "door": "email", "app": "email", "at": "2026-12-06T10:00:00Z", "state": "open"]) {
            try expectEqual(knock.caseID, id)
            try expect(cases.contains(id), "the knock's case is listed")
        }
        for (reply, id) in try items("replies", TafDoors.HeldReply.self, ["door": "email", "text": "Hi", "text_sha256": "3639efcd08abb273b1619e82e78c29a7df02c1051b1820e99fc395dcaa3326b8", "words": ["line": "Rae wrote a reply to Ben.", "send": "Send", "discard": "Don't send", "prompt": "Send this reply to Ben", "changed": "Changed."]]) {
            try expectEqual(reply.caseID, id)
            try expect(cases.contains(id), "the reply's case is listed")
        }
        for (writer, id) in try items("unanswered", TafDoors.Unanswered.self, ["door": "email", "words": ["line": "Rae can't do what Ben asked.", "reply": "Answer them yourself", "ignore": "Ignore", "prompt": "Send your answer to Ben", "changed": "Nothing was sent."]]) {
            try expectEqual(writer.caseID, id)
            try expect(cases.contains(id), "the writer's case is listed")
        }
    },
    Test("tafs cloud's held draft with its reasons (contracts/door-case-concerns.json), in French and English: each reason read exactly as worded, and Send drawn with them") {
        let file = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/door-case-concerns.json"))
        let answer = try ((JSONSerialization.jsonObject(with: file) as? [String: Any])?["answer"] as? [String: Any]).unwrap("the answer")
        try expectEqual(Set(answer.keys), ["fr", "en"])
        for (lang, value) in answer {
            // The contract keeps the proposal and actions; a case's own fields are filled in to read it as one.
            let body = try (value as? [String: Any]).unwrap(lang).merging(["id": "c1", "door": "email", "from": "ben@partner.example", "status": "waiting_on_you", "at": "2026-12-06T10:00:00.000Z"]) { kept, _ in kept }
            let read = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: body))
            let concerns = try ((body["proposal"] as? [String: Any])?["concerns"] as? [String]).unwrap("\(lang)'s concerns")
            try expect(!concerns.isEmpty, "the contract has reasons in \(lang)")
            try expectEqual(read.proposal?.concerns, concerns)
            try expect(read.proposal?.concernsUnread == false, "\(lang)'s reasons read")
            try expect(read.drawnActions.contains { $0.id == "send" }, "Send is drawn with its reasons in \(lang)")
        }
    },
    Test("the thread reads tafs cloud's lines: its state, source and since, a reply's Sent by, and the note's and draft's time and lines") {
        let body: [String: Any] = [
            "id": "c1", "door": "email", "from": "lucie@shop.example", "name": "Lucie Martin", "status": "waiting_on_you",
            "at": "2026-12-14T09:12:00.000Z", "source_line": "By email", "since_line": "Since 14 Dec",
            "state": ["code": "waiting_on_you", "label": "Needs you", "tone": "waiting_on_you"],
            "messages": [
                ["dir": "in", "from": "lucie@shop.example", "at": "2026-12-14T09:12:00.000Z", "text": "Where is it?"],
                ["dir": "out", "from": "support@us.example", "by": "taf", "by_line": "Sent by Support", "at": "2026-12-14T09:20:00.000Z"],
            ],
            "proposal": [
                "kind": "draft",
                "reason": ["by": "taf", "label": "Note from Support", "text": "Delivered yesterday.", "at": "2026-12-14T09:13:00.000Z",
                           "line": "Note from Support · not sent to Lucie Martin", "short_line": "Note from Support · not sent"],
                "draft": ["to": "lucie@shop.example", "subject": "Re: Order", "text": "Hello", "text_sha256": "ab",
                          "at": "2026-12-14T09:13:00.000Z", "line": "To Lucie Martin · by email · not sent yet", "short_line": "Not sent yet"],
            ] as [String: Any],
        ]
        let read = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: body))
        try expectEqual(read.state?.label, "Needs you")
        try expectEqual(read.sourceLine, "By email")
        try expectEqual(read.sinceLine, "Since 14 Dec")
        try expectEqual(read.messages.map(\.byLine), [nil, "Sent by Support"])
        try expectEqual(read.proposal?.reason?.at, "2026-12-14T09:13:00.000Z")
        try expectEqual(read.proposal?.reason?.shortLine, "Note from Support · not sent")
        try expectEqual(read.proposal?.draft?.line, "To Lucie Martin · by email · not sent yet")
        try expectEqual(read.proposal?.draft?.shortLine, "Not sent yet")
        // Served before the lines are: the case reads as before, with none of them.
        var bare = body
        for key in ["source_line", "since_line", "state"] { bare[key] = nil }
        bare["proposal"] = ["kind": "draft", "reason": ["by": "taf", "label": "Note from Support", "text": "Delivered yesterday."]]
        let old = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: bare))
        try expect(old.state == nil && old.sourceLine == nil && old.sinceLine == nil, "no line of the app's own")
        try expect(old.proposal?.reason?.line == nil && old.proposal?.reason?.at == nil, "the note keeps its label")
        // A state or line that doesn't read is left out, never a failed case.
        var odd = body
        odd["state"] = "needs you"; odd["source_line"] = 3
        let kept = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: odd))
        try expect(kept.state == nil && kept.sourceLine == nil, "an odd line is dropped")
        try expectEqual(kept.messages.count, 2)
    },
    Test("a file's name from outside is drawn without direction marks, zero-width characters or controls: it can't lie about its kind") {
        for mark in ["\u{202A}", "\u{202B}", "\u{202C}", "\u{202D}", "\u{202E}", "\u{2066}", "\u{2067}", "\u{2068}", "\u{2069}",
                     "\u{200B}", "\u{200C}", "\u{200D}", "\u{200E}", "\u{200F}", "\u{061C}", "\u{FEFF}",
                     "\u{206A}", "\u{206F}", "\u{E0001}", "\u{E0041}", "\u{E007F}",
                     "\u{00AD}", "\u{180E}", "\u{2060}", "\u{2061}", "\u{2062}", "\u{2063}", "\u{2064}"] {
            let shown = DoorCase.fileName("invoice\(mark)fdp.exe")
            try expect(shown == "invoicefdp.exe", "U+\(String(mark.unicodeScalars.first!.value, radix: 16)) dropped: \(shown)")
        }
        try expectEqual(DoorCase.fileName("a\nb\u{2028}c.pdf"), "a b c.pdf")
        let message = DoorCase.Message(dir: "in", from: "x@y.example", attachmentNames: ["report\u{202E}fdp.exe", "\u{200B}", "photo.jpg"], at: "2026-12-14T09:12:00Z")
        try expectEqual(message.shownAttachmentNames, ["reportfdp.exe", "photo.jpg"])
    },
    Test("the writer's name, the subject and a message's sender are drawn cleaned too: a mark in them can't reorder what's read") {
        let body: [String: Any] = [
            "id": "c1", "door": "email", "from": "lucie@shop.example", "name": "Lucie\u{202E}nitraM", "status": "waiting_on_you",
            "subject": "Refund \u{2066}€00.01\u{2069}", "at": "2026-12-14T09:12:00.000Z",
            "messages": [["dir": "in", "from": "x\u{200B}@shop.example", "name": "Lu\u{2060}cie", "at": "2026-12-14T09:12:00.000Z"]],
        ]
        let read = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: body))
        try expectEqual(read.who, "LucienitraM")
        try expectEqual(read.shownSubject, "Refund €00.01")
        try expectEqual(read.messages.first?.writer, "Lucie")
        var nameless = body
        nameless["name"] = "\u{200B}"
        nameless["subject"] = "\u{202E}"
        let bare = try AccountClient.decoder.decode(DoorCase.self, from: JSONSerialization.data(withJSONObject: nameless))
        try expectEqual(bare.who, "lucie@shop.example")
        try expect(bare.shownSubject == nil, "a subject of marks only isn't drawn")
        var rowBody = body
        rowBody["messages"] = 1
        let row = try AccountClient.decoder.decode(DoorCaseRow.self, from: JSONSerialization.data(withJSONObject: rowBody))
        try expectEqual(row.who, "LucienitraM")
        try expectEqual(row.shownSubject, "Refund €00.01")
    },
    Test("a case after the taf replied on its own reads as tafs cloud's contract: each sent message's by_line, the source and since lines") {
        let file = URL(fileURLWithPath: ".shared/contracts/door-case-sent.json")
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let answer = try JSONSerialization.data(withJSONObject: root?["answer"] ?? [:])
        let sent = try AccountClient.decoder.decode(DoorCase.self, from: answer)
        try expectEqual(sent.sourceLine, "By email")
        try expectEqual(sent.sinceLine, "Since 24 Oct")
        // Only a sent message names whose reply it was; one that came in has no by_line.
        try expectEqual(sent.messages.map(\.byLine), [nil, "Sent by Refunds"])
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
