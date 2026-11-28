import Foundation

private let words = #"{"line":"Rae can't do what Ben asked: the app it needs isn't connected.","connect":"Connect an app","reply":"Answer them yourself","ignore":"Ignore","prompt":"Send this reply to Ben","changed":"The reply changed since you read it."}"#
private let otherWords = #"{"line":"Rae can't do what Ana asked.","reply":"Answer them yourself","ignore":"Ignore","prompt":"Send this reply to Ana","changed":"The reply changed since you read it."}"#

let tafUnansweredTests: [Test] = [
    Test("the doors read lists the writers the taf couldn't help, apart from the replies, each with tafs cloud's words; one that doesn't read is left out, never the rest") {
        let body = """
        {"doors":[],"apps":[],"knocks":[],"replies":[],"unanswered":[
          {"run":"run_1","door":"d1","to":"Ben","subject":"Refund","at":"2026-11-28T08:00:00Z","cant_do":"no_app","words":\(words)},
          {"run":"run_2","door":"d1","to":"Ana","at":"2026-11-28T08:01:00Z","cant_do":"other","words":\(otherWords)},
          {"run":"run_3","door":"d1","to":"Cy","at":"2026-11-28T08:02:00Z","cant_do":"unfinished"},
          {"run":"","door":"d1","to":"Di","cant_do":"other","words":\(otherWords)}
        ]}
        """
        let page = try AccountClient.decoder.decode(TafDoors.Page.self, from: Data(body.utf8))
        try expectEqual(page.unanswered.map(\.run), ["run_1", "run_2"])
        try expectEqual(page.unanswered[0].cantDo, "no_app")
        try expectEqual(page.unanswered[0].words.connect, "Connect an app")
        try expect(page.unanswered[1].words.connect == nil, "Connect an app comes only for no_app")
        try expect(page.replies.isEmpty, "never counted as a reply")
        let older = try AccountClient.decoder.decode(TafDoors.Page.self, from: Data(#"{"doors":[],"apps":[],"knocks":[],"replies":[]}"#.utf8))
        try expect(older.unanswered.isEmpty, "a tafs cloud before them: none")
    },
    Test("a needs_setup writer reads with what the taf needs in tafs cloud's words, and no Connect an app; needs itself is never drawn") {
        let body = """
        {"doors":[],"apps":[],"knocks":[],"replies":[],"unanswered":[
          {"run":"run_7","door":"d1","to":"Ben","at":"2026-11-28T10:40:00Z","cant_do":"needs_setup","needs":["sheet","folder"],
           "words":{"line":"File receipts needs something from you before it can do what Ben asked: a spreadsheet and a folder. Their message waits here, and they haven't been answered.","reply":"Answer them yourself","ignore":"Ignore","prompt":"Send this reply to Ben","changed":"The reply changed since you read it.","setup":"Add to the setup","setup_text":"Someone asked File receipts for something it can't do yet: it needs a spreadsheet and a folder. Add it to the setup."}},
          {"run":"run_8","door":"d1","to":"Ana","at":"2026-11-28T10:41:00Z","cant_do":"needs_setup",
           "words":{"line":"File receipts needs something from you before it can do what Ana asked. Their message waits here, and they haven't been answered.","reply":"Answer them yourself","ignore":"Ignore","prompt":"Send this reply to Ana","changed":"The reply changed since you read it."}}
        ]}
        """
        let page = try AccountClient.decoder.decode(TafDoors.Page.self, from: Data(body.utf8))
        try expectEqual(page.unanswered.map(\.run), ["run_7", "run_8"])
        try expectEqual(page.unanswered.map(\.cantDo), ["needs_setup", "needs_setup"])
        try expect(page.unanswered[0].words.line.contains("a spreadsheet and a folder"), "what it needs, in tafs cloud's words")
        try expect(page.unanswered.allSatisfy { $0.words.connect == nil }, "no Connect an app: nothing to connect")
        try expectEqual(page.unanswered[0].addToSetup?.button, "Add to the setup")
        try expect(page.unanswered[0].addToSetup?.text.hasSuffix("Add it to the setup.") == true, "the need written in, as sent")
        try expect(page.unanswered[0].addToSetup?.text.contains("Ben") == false, "it names no writer")
        try expect(page.unanswered[1].addToSetup == nil, "none sent: no Add to the setup")
    },
    Test("Add to the setup is drawn only with both its words and the need written in, each with something in it") {
        func item(_ extra: String) throws -> TafDoors.Unanswered {
            let body = #"{"run":"r","door":"d","to":"Ben","cant_do":"needs_setup","words":{"line":"x","reply":"r","ignore":"i","prompt":"p","changed":"c"\#(extra)}}"#
            return try AccountClient.decoder.decode(TafDoors.Unanswered.self, from: Data(body.utf8))
        }
        try expect(try item(#","setup":"Add to the setup""#).addToSetup == nil, "no need written in")
        try expect(try item(#","setup_text":"Add a folder.""#).addToSetup == nil, "no button words")
        try expect(try item(#","setup":" ","setup_text":"Add a folder.""#).addToSetup == nil, "empty button words")
        try expect(try item(#","setup":"Add to the setup","setup_text":"\n""#).addToSetup == nil, "an empty need")
        try expectEqual(try item(#","setup":"Add to the setup","setup_text":"Add a folder.""#).addToSetup?.text, "Add a folder.")
    },
    Test("an own answer is sendable only with words in it; its length is tafs cloud's to judge") {
        try expect(!TafDoors.Unanswered.sendable(""), "empty")
        try expect(!TafDoors.Unanswered.sendable("  \n "), "only spaces")
        try expect(TafDoors.Unanswered.sendable("Hi Ben, I'll look at it today."), "words")
        try expect(TafDoors.Unanswered.sendable(String(repeating: "a", count: 5000)), "a long one goes, and tafs cloud says if it's too long")
    },
    Test("Answer them yourself is one act on the security key: POST to the run, with exactly {action, text, text_sha256} in sorted keys, the text as typed") {
        let text = "Hi Ben,\nI'll send it by 5/12."
        let hash = String(repeating: "b", count: 64)
        let act = KeyAct.sendOwnReply(taf: "taf/1", run: "run 1", text: text, textSHA256: hash)
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/tafs/taf%2F1/doors/replies/run%201")
        try expectEqual(String(decoding: act.body, as: UTF8.self), #"{"action":"send","text":"Hi Ben,\nI'll send it by 5/12.","text_sha256":"\#(hash)"}"#)
        // What's signed carries the text exactly: decoded, it's the same string.
        let sent = try JSONSerialization.jsonObject(with: act.body) as? [String: String]
        try expectEqual(sent?["text"], text)
        try expectEqual(act.title(try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings")), device: "Send this reply to Ben"), "Send this reply to Ben")
    },
]
