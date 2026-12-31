import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

let cardsThread = #"""
{"working":false,"items":[
  {"type":"card","card":{"key":"s1:plan-1","session":"s1","component":{"id":"plan-1","type":"confirm","title":"Refunds up to €100","text":"It refunds on its own up to €100, and asks you above.","options":[{"label":"Agree","value":"agree"},{"label":"Change something","value":"change"},{"label":"","value":"x"},{"label":"No value"},7],"waits":"owner"}}},
  {"type":"card","card":{"key":"s1:plan-0","answer":{"state":"answered","words":"Agree","at":"2026-11-14T18:00:00Z"},"component":{"id":"plan-0","type":"confirm","options":[{"label":"Agree","value":"agree"}]}}},
  {"type":"card","card":{"key":"s1:approval-1","session":"s1","component":{"id":"approval-1","type":"approval","title":"Connect Qonto","options":[{"label":"Approve","value":"approved"}],"waits":"owner"}}},
  {"type":"card","card":{"key":"s1:signin-1","component":{"id":"signin-1","type":"sign_in","waits":"owner"}}},
  {"type":"card","card":{"component":{"type":"confirm"}}}
]}
"""#

private func cards() throws -> [Thread.Card] {
    try JSONDecoder().decode(Thread.Page.self, from: Data(cardsThread.utf8)).items.compactMap { if case .card(let card, _) = $0 { return card } else { return nil } }
}

/// tafs cloud's line for a sign-in wider than the job, in English (kiff/tafs `card_wider`).
let widerLine = "The sign-in for Google Sheets can't be narrowed to this job: it asks for more access than the taf uses. The taf still uses only its own tools."

/// One waiting card of this kind, with `more` in its component, read as a thread.
private func one(_ type: String, _ more: String) throws -> Thread.Card? {
    let json = #"{"items":[{"type":"card","card":{"key":"s1:c-1","session":"s1","component":{"id":"c-1","type":"\#(type)","title":"Connect Google Sheets","service":"Google Sheets","waits":"owner"\#(more)}}}]}"#
    let page = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8))
    guard case .card(let card, _) = page.items.first else { return nil }
    return card
}

/// tafs cloud's Coach conversation at the pin (`.shared/contracts/coach-conversation.json`, written by its
/// tests), with its approval waiting and marked as `markWider` marks it on a read with the device's proof,
/// and a sign-in for the same grant beside it: `{...card, wider: {words}}`.
func widerConversation(_ words: String) throws -> String {
    let fixture = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/coach-conversation.json"))
    guard let root = try JSONSerialization.jsonObject(with: fixture) as? [String: Any], var answer = root["answer"] as? [String: Any],
          var items = answer["items"] as? [[String: Any]] else { throw Failure(description: "coach-conversation.json has no items") }
    guard let at = items.firstIndex(where: { (($0["card"] as? [String: Any])?["component"] as? [String: Any])?["type"] as? String == "approval" }),
          var card = items[at]["card"] as? [String: Any], var component = card["component"] as? [String: Any] else {
        throw Failure(description: "coach-conversation.json has no approval card")
    }
    // tafs cloud marks only a card that still waits.
    card["answer"] = nil
    component["wider"] = ["words": words]
    card["component"] = component
    items[at]["card"] = card
    var signIn = card
    var signInComponent = component
    signInComponent["type"] = "sign_in"
    signInComponent["id"] = "sign-in-stripe"
    signInComponent["service"] = "Stripe"
    signIn["component"] = signInComponent
    signIn["key"] = "sess1#sign-in-stripe"
    items.insert(["type": "card", "card": signIn], at: at + 1)
    answer["items"] = items
    return String(decoding: try JSONSerialization.data(withJSONObject: answer), as: UTF8.self)
}

/// tafs cloud's line for Stripe, as its English `card_wider` writes it.
let stripeWider = "The sign-in for Stripe can't be narrowed to this job: it asks for more access than the taf uses. The taf still uses only its own tools."

private func cloud(_ answers: [(Int, String)]) -> (CloudClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (CloudClient(transport: transport, session: session), transport)
}

let coachCardTests: [Test] = [
    // A question card answered in words, or taken back by Coach, is drawn folded with nothing to tap: `wrote` with "You
    // answered in your own words." (the contract's own case), and `no_answer` with `taken_back` with tafs cloud's words for
    // it, or that Coach changed the request where it sends none, never as answered.
    // An approval card Coach took back, or the person wrote past, folds to that line too: never drawn as nothing, as a
    // replaced draft once was on the Mac (the notes look of v0.1-37, where the Friday card vanished), and never as answered.
    Test("an approval card served taken back or written past is drawn folded with its line, never as nothing and never as asking") {
        let json = #"{"items":[{"type":"card","card":{"key":"s1:a1","session":"s1","component":{"id":"a1","type":"approval","title":"Friday call-backs' Card","waits":"owner"},"answer":{"state":"no_answer","words":"Taken back by Coach","taken_back":true}}}]}"#
        let card = try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).cards.first
        try expect(card?.type == "approval" && card?.takenBack == true && card?.takenBackWords == "Taken back by Coach", "taken back, with tafs cloud's words")
        try expect(card.map { ApprovalLines.answer($0) } == .some(nil), "never read as approved or declined")
        let view = try String(contentsOf: URL(fileURLWithPath: "Sources/App/coach/CoachView.swift"), encoding: .utf8)
        guard let fn = view.range(of: "private func approval(_ card: Thread.Card) -> some View {"),
              let back = view.range(of: "} else if card.takenBack && !open {", range: fn.upperBound..<view.endIndex),
              let wrote = view.range(of: "} else if card.answerState == \"wrote\" && !open {", range: fn.upperBound..<view.endIndex),
              let live = view.range(of: "} else if replaced || open || card.waitsForPerson || state.isFailure {", range: fn.upperBound..<view.endIndex) else {
            throw Failure(description: "the approval card's ways")
        }
        try expect(back.lowerBound < live.lowerBound && wrote.lowerBound < live.lowerBound, "both fold before the live card's way")
    },
    Test("a question card served wrote, taken back or stopped reads so, and is drawn folded, never as still asking") {
        let fixture = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/coach-conversation.json"))
        guard let root = try JSONSerialization.jsonObject(with: fixture) as? [String: Any], let answer = root["answer"] else {
            throw Failure(description: "coach-conversation.json has no answer")
        }
        let page = try JSONDecoder().decode(Thread.Page.self, from: JSONSerialization.data(withJSONObject: answer))
        guard let limits = page.cards.first(where: { $0.id == "limits" }) else { throw Failure(description: "the contract's question card") }
        try expect(limits.answerState == "wrote" && !limits.takenBack && limits.answered == nil, "written past, not chosen, not taken back")
        func card(_ answer: String) throws -> Thread.Card? {
            let json = #"{"items":[{"type":"card","card":{"key":"s1:q1","session":"s1","component":{"id":"q1","type":"questions","waits":"owner","questions":[{"id":"a","text":"When?","options":[{"value":"9","label":"9:00"}]}]},"answer":"# + answer + #"}}]}"#
            return try JSONDecoder().decode(Thread.Page.self, from: Data(json.utf8)).cards.first
        }
        let said = try card(#"{"state":"no_answer","words":"Taken back by Coach","taken_back":true}"#)
        try expect(said?.takenBack == true && said?.takenBackWords == "Taken back by Coach", "taken back, with tafs cloud's words")
        let bare = try card(#"{"state":"no_answer","words":"","taken_back":true}"#)
        try expect(bare?.takenBack == true && bare?.takenBackWords == nil, "taken back, with none of its words")
        let stopped = try card(#"{"state":"no_answer","words":""}"#)
        try expect(stopped?.takenBack == false && stopped?.answerState == "no_answer", "a card that only stopped waiting isn't taken back")
        let view = try String(contentsOf: URL(fileURLWithPath: "Sources/App/coach/CoachView.swift"), encoding: .utf8)
        guard let back = view.range(of: "} else if card.takenBack {"), let wrote = view.range(of: "} else if card.answerState == \"wrote\" {"),
              let live = view.range(of: "QuestionsCard(model: model, card: card, mayUseCoach: mayUseCoach)") else {
            throw Failure(description: "the question card's ways")
        }
        guard let stoppedWay = view.range(of: "} else if card.answerState == \"no_answer\" {") else { throw Failure(description: "the stopped card's way") }
        try expect(back.lowerBound < live.lowerBound && wrote.lowerBound < live.lowerBound, "both fold before the live card is reached")
        try expect(back.lowerBound < stoppedWay.lowerBound && stoppedWay.lowerBound < live.lowerBound, "one that only stopped waiting folds after taken back, before the live card")
        try expect(view.contains("outcomeLine(\"clock\", Theme.dim, words(\"coach.answer.no_answer\"))"), "one that stopped waiting says so")
        try expect(view.contains("card.takenBackWords ?? words(\"coach.setup_changed_request_see_below\")"), "taken back never reads as answered")
        try expect(view.contains("outcomeLine(\"checkmark.circle.fill\", Theme.ok, words(\"coach.answer.wrote\"))"), "written past says so")
    },
    Test("What this taf may do, by kind: KIFF's class, floor and kind_known on each grant, read leniently, as the iPad's") {
        func rows(_ grants: String) throws -> [ToolKindRow] {
            let json = #"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":["# + grants + #"]}]}"#
            return ToolKinds.rows(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)).cards ?? [])
        }
        let r = try rows("""
        {"action":"gmail.list","title":"Read your inbox","tool_class":"read","kind_floor":"read","gate":"none","kind_choices":["read","irreversible","delete"]},
        {"action":"gmail.label","title":"Add a label","tool_class":"irreversible","kind_floor":"write","gate":"asks","kind_choices":["write","irreversible","delete"]},
        {"action":"gmail.draft","title":"Save a draft","tool_class":"write","kind_floor":"write","gate":"none","kind_choices":["write","irreversible","delete"]},
        {"action":"gmail.send","title":"Send","tool_class":"irreversible","kind_floor":"irreversible","kind_known":true,"gate":"asks","kind_choices":["irreversible","delete"]},
        {"action":"shop.refund","title":"Refund","tool_class":"money","kind_floor":"money","gate":"asks","kind_choices":["money"]},
        {"action":"old.tool"}
        """)
        try expectEqual(r.map(\.action), ["gmail.list", "gmail.label", "gmail.draft", "gmail.send", "shop.refund"])
        try expectEqual(r.map(\.sureness), [.unmarked, .guessed, .unmarked, .known, .unmarked])
        try expectEqual(r[1].choices, [.write, .irreversible, .delete])
        try expectEqual(r[4].choices, [.money])
        try expectEqual(ToolKinds.groups(r).map(\.kind), [.read, .write, .irreversible, .money])
        // A value of another shape is none, never the draft with it.
        let odd = try rows(#"{"action":"a.b","tool_class":7},{"action":"a.c","tool_class":"write","kind":["x"],"kind_known":"yes","gate":"none","kind_choices":["write","irreversible","delete"]}"#)
        try expectEqual(odd.map(\.action), ["a.c"])
        try expectEqual(odd.first?.sureness, .unmarked)
        // A click on a mark says why: KIFF guessed it, or KIFF checked it for the app; an unmarked row says nothing, nor a
        // known one whose app isn't read yet.
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(ToolKinds.why(r[1], app: "Gmail", words), words("may_do.kind.guessed_why"))
        try expectEqual(ToolKinds.why(r[3], app: "Gmail", words), "Checked by KIFF for Gmail. You can make it stricter.")
        try expectEqual(ToolKinds.why(r[3], app: " ", words), nil)
        try expectEqual(ToolKinds.why(r[0], app: "Gmail", words), nil)
    },
    Test("a tool KIFF doesn't know on a read floor is not known, may be said to only read, and stays under its class, as the iPhone's") {
        func rows(_ grants: String, picks: [String: ToolKind] = [:]) throws -> [ToolKindRow] {
            let json = #"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":["# + grants + #"]}]}"#
            return ToolKinds.rows(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)).cards ?? [], picks: picks)
        }
        let grants = #"{"action":"wiki.page","title":"Read a page","tool_class":"irreversible","kind_floor":"read","kind_unknown":true,"gate":"asks","kind_choices":["read","irreversible","delete"]},{"action":"gmail.label","title":"Add a label","tool_class":"irreversible","kind_floor":"write","gate":"asks","kind_choices":["write","irreversible","delete"]},{"action":"gmail.list","title":"Read your inbox","tool_class":"read","kind_floor":"read","kind_known":true,"gate":"none","kind_choices":["read","irreversible","delete"]}"#
        let r = try rows(grants)
        try expectEqual(r[0].sureness, .unknown)
        try expectEqual(r[0].choices, [.read, .irreversible, .delete])
        try expectEqual(r[0].kind, .irreversible)
        try expectEqual(r[1].sureness, .guessed)
        try expectEqual(r[2].sureness, .known)
        try expectEqual(ToolKinds.unknownCount(r), 1)
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(ToolKinds.why(r[0], app: "Wiki", words), words("may_do.kind.unknown_why", ["app": "Wiki"]))
        // Said: it signs read, marked so, and stays under its class; a pick that isn't a row's choice is dropped.
        let said = try rows(grants, picks: ["wiki.page": .read, "gmail.label": .read])
        try expectEqual(said[0].kind, .read)
        try expect(said[0].saidReads, "marked as the person's word")
        try expectEqual(said[1].kind, .irreversible)
        try expectEqual(ToolKinds.groups(said).first { $0.rows.contains { $0.action == "wiki.page" } }?.kind, .irreversible)
        // A read class on a read floor isn't "not known": nothing is stricter to say, so it stays unmarked.
        let reads = try rows(#"{"action":"wiki.list","title":"List pages","tool_class":"read","kind_floor":"read","gate":"none","kind_choices":["read","irreversible","delete"]}"#)
        try expectEqual(reads[0].sureness, .unmarked)
        try expectEqual(ToolKinds.unknownCount(reads), 0)
        // KIFF's word, on any floor: one unknown tool on a read floor and one on its class are two, and the second
        // offers no "It only reads"; a `"true"` string isn't KIFF's word.
        let two = try rows(#"{"action":"wiki.page","title":"Read a page","tool_class":"irreversible","kind_floor":"read","kind_unknown":true,"gate":"asks","kind_choices":["read","irreversible","delete"]},{"action":"wiki.edit","title":"Edit a page","tool_class":"write","kind_floor":"write","kind_unknown":true,"gate":"asks","kind_choices":["write","irreversible","delete"]},{"action":"wiki.tag","title":"Tag","tool_class":"write","kind_floor":"write","kind_unknown":"true","gate":"none","kind_choices":["write","irreversible","delete"]}"#)
        try expectEqual(two.map(\.sureness), [.unknown, .unknown, .unmarked])
        try expectEqual(ToolKinds.unknownCount(two), 2)
        try expectEqual(words.count("may_do.kind.unknown_count", ToolKinds.unknownCount(two)), "2 tools KIFF doesn't know")
        try expect(!two[1].choices.contains(.read), "no It only reads off a read floor")
        try expectEqual(ToolKinds.why(two[1], app: "Wiki", words), words("may_do.kind.unknown_why_write"))
        // A read class on a read floor that KIFF doesn't know: not known, but nothing stricter to say, so no It only reads.
        let readClass = try rows(#"{"action":"wiki.count","title":"Count pages","tool_class":"read","kind_floor":"read","kind_unknown":true,"gate":"asks","kind_choices":["read","irreversible","delete"]}"#)
        try expectEqual(readClass[0].sureness, .unknown)
        try expect(!readClass[0].mayBeSaidToRead, "a read class: nothing to say")
        try expectEqual(ToolKinds.why(readClass[0], app: "Wiki", words), words("may_do.kind.unknown_why_write"))
        let section = try String(contentsOfFile: "Sources/App/coach/ToolKindsSection.swift", encoding: .utf8)
        try expect(section.contains("} else if row.mayBeSaidToRead {"), "the button is drawn only where it may be said")
    },
    Test("a tool's choices are KIFF's kind_choices as served: never write on a read floor, none served offers nothing, as the iPhone's") {
        func rows(_ grants: String, picks: [String: ToolKind] = [:]) throws -> [ToolKindRow] {
            let json = #"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":["# + grants + #"]}]}"#
            return ToolKinds.rows(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)).cards ?? [], picks: picks)
        }
        let r = try rows(#"{"action":"desk.reply","title":"Reply","tool_class":"write","kind_floor":"read","kind_choices":["read","irreversible","delete"]},{"action":"desk.read","title":"Read","tool_class":"read","kind_floor":"read"},{"action":"desk.tag","title":"Tag","tool_class":"write","kind_floor":"write","kind_choices":["write","shiny","delete"]},{"action":"desk.note","title":"Note","tool_class":"write","kind_floor":"write","kind_choices":"write"}"#)
        try expectEqual(r.first { $0.action == "desk.reply" }?.choices, [.read, .irreversible, .delete])
        try expect(r.first { $0.action == "desk.reply" }?.choices.contains(.write) == false, "never write on a read floor")
        try expectEqual(r.first { $0.action == "desk.read" }?.choices, [])
        // A list with a kind this app doesn't know offers nothing, as the iPhone's and Android's.
        try expectEqual(r.first { $0.action == "desk.tag" }?.choices, [])
        try expectEqual(r.first { $0.action == "desk.note" }?.choices, [])
        // The picks KIFF serves, as stored and as signed: the first grant per action, nothing without a draft.
        let decoded = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":[{"action":"desk.reply","tool_class":"write","kind_floor":"read","kind_choices":["read","irreversible","delete"]},{"action":"desk.read","tool_class":"write","kind_floor":"read"}]},{"grants":[{"action":"desk.reply","tool_class":"write","kind_floor":"write","kind_choices":["write"]}]}]}"#.utf8))
        try expectEqual(ToolKinds.servedPicks(["desk.reply": .read, "desk.read": .read], in: decoded), ["desk.reply": .read])
        try expectEqual(ToolKinds.servedPicks(["desk.reply": .write], in: decoded), [:])
        try expectEqual(ToolKinds.servedPicks(["desk.reply": .read], in: nil), [:])
        // A pick is kept only where KIFF offers it.
        let picked = try rows(#"{"action":"desk.read","title":"Read","tool_class":"write","kind_floor":"read"}"#, picks: ["desk.read": .read])
        try expect(picked.first?.picked == false, "no read offered by KIFF: the pick isn't kept")
    },
    Test("the setup's confirm carries the person's kinds beside its version, in the bytes the key signs, and is as before with none") {
        let picks = KindPicks(kinds: ["wiki.page": "read", "a.b": "irreversible"], kindsSaid: ["c1": "sha256:ab"])
        let act = KeyAct.confirmDraftKinds(id: "d1", version: "v2", kinds: picks)
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/me/agent-drafts/d1/confirm")
        try expectEqual(String(decoding: act.body, as: UTF8.self), #"{"kinds":{"a.b":"irreversible","wiki.page":"read"},"kinds_said":{"c1":"sha256:ab"},"version":"v2"}"#)
        try expectEqual(KeyAct.confirmDraftKinds(id: "d1", version: "v2", kinds: KindPicks(kinds: [:], kindsSaid: ["c1": "x"])).body,
                        KeyAct.confirmDraft(id: "d1", version: "v2").body)
        try expectEqual(String(decoding: KeyAct.confirmDraft(id: "d1", version: "v2").body, as: UTF8.self), #"{"version":"v2"}"#)
    },
    Test("a card is read with its words and its options, and an option that can't be read or answered is left out") {
        let all = try cards()
        try expectEqual(all.map(\.id), ["plan-1", "plan-0", "approval-1", "signin-1"])
        try expectEqual(all[0].title, "Refunds up to €100")
        try expectEqual(all[0].options, [.init(label: "Agree", value: "agree"), .init(label: "Change something", value: "change")])
        try expectEqual(all[0].waitsForPerson, true)
        try expectEqual(all[0].isChoice, true)
        try expectEqual(all[1].answered, "Agree")
        try expectEqual(all[1].waitsForPerson, false)
    },
    Test("a card whose answer is a signature is never a choice to tap, whatever options it carries") {
        let all = try cards()
        try expectEqual(all[2].grants, true)
        try expectEqual(all[2].isChoice, false)
        try expectEqual(all[3].grants, true)
        try expectEqual(all[3].isChoice, false)
    },
    Test("a sign-in wider than the job is read from an approval's and a sign-in's wider.words, as sent") {
        for type in ["approval", "sign_in"] {
            let card = try one(type, #","wider":{"words":"\#(widerLine)"}"#)
            try expectEqual(card?.widerWords, widerLine)
            try expectEqual(card?.grants, true)
        }
        // As sent: tafs cloud's words, never the app's.
        try expectEqual(try one("approval", #","wider":{"words":"  Ça demande plus.\n"}"#)?.widerWords, "  Ça demande plus.\n")
    },
    Test("a wider mark that is missing, blank or of another shape is no line, and the card reads as before") {
        let odd = [#""#, #","wider":null"#, #","wider":"yes""#, #","wider":true"#, #","wider":[]"#, #","wider":{}"#,
                   #","wider":{"words":"  "}"#, #","wider":{"words":3}"#, #","wider":{"words":null}"#, #","wider":{"said":"more"}"#]
        for more in odd {
            for type in ["approval", "sign_in"] {
                guard let card = try one(type, more) else { throw Failure(description: "\(type) with \(more) wasn't read") }
                try expectEqual(card.widerWords, nil)
                try expectEqual(card.title, "Connect Google Sheets")
                try expectEqual(card.service, "Google Sheets")
                try expectEqual(card.waitsForPerson, true)
            }
        }
    },
    Test("Coach's thread read carries this device's planque proof, and the wider card tafs cloud then sends reaches the card", awaiting: {
        let proof = "t=1794830400,v1=c2lnbmVk,d=dev_mac"
        let (client, transport) = cloud([(200, try widerConversation(stripeWider)), (200, try widerConversation(stripeWider))])
        let page = try await client.thread(of: "taf-cccc0000000000000000", session: "sess1", proof: proof)
        // What tafs cloud's markSigns reads before it marks anything: the proof, as signed, and no ?can=.
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/tafs/taf-cccc0000000000000000/conversation/sess1")
        try expectEqual(transport.sent[0].headers["Planque-Device-Signature"], proof)
        let cards = page.items.compactMap { item -> Thread.Card? in if case .card(let card, _) = item { return card } else { return nil } }
        guard let approval = cards.first(where: { $0.type == "approval" }), let signIn = cards.first(where: { $0.type == "sign_in" }) else {
            throw Failure(description: "no approval and sign-in read")
        }
        try expectEqual(approval.widerWords, stripeWider)
        try expectEqual(approval.waitsForPerson, true)
        try expectEqual(approval.title, "Connect Stripe")
        try expectEqual(signIn.widerWords, stripeWider)
        try expectEqual(signIn.service, "Stripe")
        // The rest of the thread reads as before: a card with no mark has no line.
        try expectEqual(cards.filter { $0.widerWords != nil }.map(\.type), ["approval", "sign_in"])
        // Without a proof, nothing is sent for it.
        _ = try await client.thread(of: "taf-cccc0000000000000000")
        try expectEqual(transport.sent[1].path, "/v1/tafs/taf-cccc0000000000000000/conversation")
        try expectEqual(transport.sent[1].headers["Planque-Device-Signature"], nil)
    }),
    Test("an answer is one of the card's own options, sent as data to that card in its chat", awaiting: {
        let all = try cards()
        let (client, transport) = cloud([(200, "{}")])
        try await client.answer(all[0], with: all[0].options[0], in: "taf-coach")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/tafs/taf-coach/components/plan-1/answer")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[0].body), ["answer": "agree", "session": "s1"])
    }),
    Test("an Agree over KIFF's rows names them and carries this device's planque read; no other answer carries either", awaiting: {
        let all = try cards()
        let proof = "t=1794830400,v1=c2lnbmVk,d=dev_mac"
        let (client, transport) = cloud([(200, "{}"), (200, "{}"), (200, "{}")])
        try await client.answer(all[0], with: all[0].options[0], in: "taf-coach", rowsDigest: "d1", proof: proof)
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[0].body),
                        ["answer": "agree", "session": "s1", "rows_digest": "d1"])
        try expectEqual(transport.sent[0].headers["Planque-Device-Signature"], proof)
        // "Change something" on the same card: neither goes, whatever the caller hands in.
        try await client.answer(all[0], with: all[0].options[1], in: "taf-coach", rowsDigest: "d1", proof: proof)
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[1].body), ["answer": "change", "session": "s1"])
        try expectEqual(transport.sent[1].headers["Planque-Device-Signature"], nil)
        // An Agree under a notice served as before: as before.
        try await client.answer(all[0], with: all[0].options[0], in: "taf-coach")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[2].body), ["answer": "agree", "session": "s1"])
        try expectEqual(transport.sent[2].headers["Planque-Device-Signature"], nil)
    }),
    Test("nothing is sent for an option that isn't the card's, or for an approval or a sign-in", awaiting: {
        let all = try cards()
        let (client, transport) = cloud([(200, "{}"), (200, "{}"), (200, "{}")])
        let attempts: [(Thread.Card, Thread.Card.Option)] = [
            (all[0], .init(label: "Approve", value: "approved")),
            (all[2], all[2].options[0]),
            (all[3], .init(label: "Signed in", value: "signed in")),
        ]
        for (card, option) in attempts {
            do { try await client.answer(card, with: option, in: "taf-coach"); throw Failure(description: "\(card.id) was answered") } catch let refusal as CloudRefusal {
                try expectEqual(refusal.code, "not_this_cards_answer")
            }
        }
        try expectEqual(transport.sent.count, 0)
    }),
    Test("every case of the shared gate vector draws as it says: the rule, the lines under it and the not-known why, as every app") {
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/card-gate.json"))) as? [String: Any]
        let cases = vector?["cases"] as? [[String: Any]] ?? []
        try expect(cases.count >= 30, "the vector holds every case")
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        for c in cases {
            let name = c["name"] as? String ?? ""
            var grant = c["grant"] as? [String: Any] ?? [:]
            grant["action"] = "t"
            let draft: [String: Any] = ["id": "d1", "agent_id": "a", "status": "pending", "version": "1", "cards": [["grants": [grant]]]]
            let rows = ToolKinds.rows(try AccountClient.decoder.decode(AccountClient.Draft.self, from: JSONSerialization.data(withJSONObject: draft)).cards ?? [])
            try expect(rows.count == 1, name)
            guard let row = rows.first else { continue }
            let rule = words(c["rule"] as? String ?? "")
            let expected = (c["rule_when"] as? Bool) == true ? words("may_do.kind.rule_when", ["rule": rule, "when": grant["gate_when"] as? String ?? ""]) : rule
            try expect(ToolKinds.rule(row, words) == expected, "\(name): \(ToolKinds.rule(row, words))")
            let lines = (c["lines"] as? [[String: Any]] ?? []).map { l -> String in
                let key = l["key"] as? String ?? ""
                return key == "may_do.kind.access_else" ? words(key, ["rule": words(l["rule"] as? String ?? "")]) : words(key)
            }
            try expect(ToolKinds.accessLines(row, words) == lines, "\(name): lines")
            let why = (c["why"] as? String).map { $0 == "may_do.kind.unknown_why" ? words($0, ["app": "Stripe"]) : words($0) }
            // The vector's why is the not-known one, drawn where KIFF doesn't know the tool or its gate, as Android's test reads it.
            let drawn = row.sureness == .unknown || row.gateNotKnown ? ToolKinds.unknownWhy(row, app: "Stripe", words) : nil
            try expect(drawn == why, "\(name): why \(drawn ?? "nil")")
        }
    },
    Test("KIFF's said-reads mark: only beside a limits gate for every call, no why, under its class; a re-pick reads the drafted kind's rule") {
        func rows(_ grants: String, picks: [String: ToolKind] = [:]) throws -> [ToolKindRow] {
            let json = #"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":["# + grants + #"]}]}"#
            return ToolKinds.rows(try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)).cards ?? [], picks: picks)
        }
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let r = try rows(#"{"action":"marked","tool_class":"irreversible","kind_floor":"read","kind":"read","kind_unknown":true,"gate":"limits","gate_from":"person_read","kind_choices":["read","irreversible","delete"]},{"action":"asks","tool_class":"irreversible","kind_floor":"read","kind":"read","gate":"asks","gate_from":"person_read","kind_choices":["read","irreversible","delete"]},{"action":"access","tool_class":"irreversible","kind_floor":"read","kind":"read","gate":"limits","gate_why":"access","gate_from":"person_read","kind_choices":["read","irreversible","delete"]},{"action":"other","tool_class":"irreversible","kind_floor":"read","kind":"read","gate":"limits","gate_from":"person_reads","kind_choices":["read","irreversible","delete"]}"#)
        try expectEqual(r.filter(\.markedRead).map(\.action), ["marked"])
        try expectEqual(ToolKinds.why(r[0], app: "Stripe", words), nil)
        try expectEqual(ToolKinds.rule(r[0], words), words("may_do.kind.opened_limits"))
        try expectEqual(ToolKinds.groups([r[0]]).map(\.kind), [.irreversible])
        try expect(!r[1].mayBeSaidToRead, "a Card already signed a read: nothing more to say")
        let picked = try rows(#"{"action":"t","tool_class":"irreversible","kind_floor":"read","kind":"read","gate":"none","kind_choices":["read","irreversible","delete"]}"#, picks: ["t": .irreversible])
        try expectEqual(ToolKinds.rule(picked[0], words), words("may_do.kind.read_rule"))
        // An access gate KIFF can't say yet names no access line; a gate_why of another value reads "not known".
        let gaps = try rows(#"{"action":"a","tool_class":"irreversible","gate":"unknown","gate_why":"access","gate_else":"limits","kind_choices":["irreversible","delete"]},{"action":"b","tool_class":"irreversible","kind_floor":"read","kind":"read","gate":"limits","gate_why":"spend","gate_from":"person_read","kind_choices":["read","irreversible","delete"]},{"action":"c","tool_class":"irreversible","gate":"unknown","gate_why":"access","kind_choices":["irreversible","delete"]}"#)
        try expectEqual(ToolKinds.accessLines(gaps[0], words), [words("may_do.kind.access_else", ["rule": words("may_do.kind.opened_limits")])])
        try expect(gaps[1].gateNotKnown && !gaps[1].markedRead, "an unknown gate_why: not known, no mark")
        try expectEqual(ToolKinds.rule(gaps[1], words), words("may_do.kind.unknown"))
        try expectEqual(ToolKinds.accessLines(gaps[2], words), [])
        // Two served gates in one kind are two headings.
        let money = try rows(#"{"action":"lookup","tool_class":"money","gate":"closed","kind_choices":["money"]},{"action":"refund","tool_class":"money","gate":"asks","kind_choices":["money"]}"#)
        try expectEqual(ToolKinds.groups(money).map(\.kind), [.money, .money])
        // Headed alike by their ordinary calls, one tool whose access calls ask and one whose are refused: two headings,
        // each with its own line, never one line true of one of them.
        let pair = try rows(#"{"action":"ask","tool_class":"delete","gate":"asks","gate_why":"access","gate_else":"limits","kind_choices":["delete"]},{"action":"shut","tool_class":"delete","gate":"closed","gate_why":"access","gate_else":"limits","kind_choices":["delete"]}"#)
        let heads = ToolKinds.groups(pair)
        try expectEqual(heads.map { $0.rows.map(\.action) }, [["ask"], ["shut"]])
        try expectEqual(heads.map { ToolKinds.accessLines($0.rows[0], words) }, [[words("may_do.kind.access_asks")], [words("may_do.kind.access_closed")]])
    },
    Test("with the picks' preview read, a row's gate is the preview's grant for its action; the kind, floor and offer stay the draft's") {
        func cards(_ grants: String) throws -> [AccountClient.Draft.Card] {
            let json = #"{"id":"d1","agent_id":"a","status":"pending","version":"1","cards":[{"grants":["# + grants + #"]}]}"#
            return try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8)).cards ?? []
        }
        let draft = try cards(#"{"action":"t","title":"Refund","tool_class":"irreversible","kind_floor":"read","kind":"irreversible","gate":"asks","kind_choices":["read","irreversible","delete"]},{"action":"u","tool_class":"money","gate":"closed","kind_choices":["money"]}"#)
        let preview = try cards(#"{"action":"t","tool_class":"write","kind_floor":"write","kind":"read","gate":"unknown","gate_when":"later","gate_from":"person_read","kind_choices":["write","irreversible","delete"]}"#)
        let r = ToolKinds.rows(draft, picks: ["t": .read], preview: preview)
        try expectEqual(r.map(\.action), ["t", "u"])
        try expectEqual(r[0].gate, .unknown)
        try expect(r[0].gateNotKnown, "the preview's unknown gate reads not known, never the draft's asks")
        try expectEqual(r[0].gateWhen, "later")
        try expectEqual(r[0].toolClass, .irreversible)
        try expectEqual(r[0].choices.first, .read)
        try expectEqual(r[0].drafted, .irreversible)
        try expect(r[0].picked && r[0].kind == .read, "the pick stays the person's")
        try expectEqual(r[0].title, "Refund")
        // An action the preview doesn't carry keeps the draft's gate; with no preview, every gate is the draft's.
        try expectEqual(r[1].gate, .closed)
        try expectEqual(ToolKinds.rows(draft, picks: ["t": .read]).map(\.gate), [.asks, .closed])
        try expectEqual(ToolKinds.rows(draft, picks: ["t": .read], preview: []).map(\.gate), [.asks, .closed])
        // A preview marks the pick `person_read` before anything is signed: the row isn't marked, so its why, and with it
        // the pick's Cancel, can still be reached.
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let unknown = try cards(#"{"action":"t","tool_class":"irreversible","kind_floor":"read","kind":"irreversible","kind_unknown":true,"gate":"asks","kind_choices":["read","irreversible","delete"]}"#)
        let said = try cards(#"{"action":"t","tool_class":"irreversible","kind_floor":"read","kind":"read","kind_from":"person","gate":"limits","gate_from":"person_read","kind_choices":["read","irreversible","delete"]}"#)
        let picked = ToolKinds.rows(unknown, picks: ["t": .read], preview: said)
        try expectEqual(picked[0].gate, .limits)
        try expect(!picked[0].markedRead, "the mark is the draft's: nothing is signed yet")
        // The Cancel (`kinds.unsay.<action>`) shows on a why, a said read, and a kind KIFF doesn't know: all three hold.
        try expect(ToolKinds.why(picked[0], app: "Stripe", words) != nil, "the picked row keeps its why, so its Cancel shows")
        try expect(picked[0].saidReads, "the pick is a said read")
        try expectEqual(picked[0].sureness, .unknown)
        // A pick that isn't a read keeps the preview's why: picked as a change, the preview closes it, and the why says so,
        // never the draft's "it asks each time… you can say it only reads".
        let closed = try cards(#"{"action":"t","tool_class":"irreversible","kind_floor":"read","kind":"irreversible","kind_from":"person","gate":"closed","kind_choices":["read","irreversible","delete"]}"#)
        let pw = ToolKinds.rows(unknown, picks: ["t": .irreversible], preview: closed)
        try expectEqual(pw[0].gate, .closed)
        try expect(!pw[0].saidReads, "a change is no said read")
        try expectEqual(ToolKinds.why(pw[0], app: "Stripe", words), words("may_do.kind.unknown_why_closed_write"))
        // Signed as a read (the draft itself says person_read): the mark shows, from the draft.
        try expect(ToolKinds.rows(said)[0].markedRead, "a draft's own mark still shows")
    },
]
