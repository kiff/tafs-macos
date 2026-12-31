import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private let words = try! Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))

/// Cards read as tafs cloud sends them, each `{key, at?, answer?, component}`.
private func page(_ cards: [String]) throws -> Thread.Page {
    let items = cards.map { #"{"type":"card","card":"# + $0 + "}" }.joined(separator: ",")
    return try JSONDecoder().decode(Thread.Page.self, from: Data((#"{"items":["# + items + "]}").utf8))
}

private func card(_ json: String) throws -> Thread.Card {
    guard let card = try page([json]).cards.first else { throw Failure(description: "no card read") }
    return card
}

/// An approval for `grant`, with `answer` (a card's `answer` object) and more in its component.
private func approval(_ id: String, grant: String? = "g_stripe", at: String? = nil, answer: String? = nil, _ more: String = "") -> String {
    let g = grant.map { #","grant":"\#($0)""# } ?? ""
    let when = at.map { #","at":"\#($0)""# } ?? ""
    let answered = answer.map { #","answer":"# + $0 } ?? ""
    return #"{"key":"s1#\#(id)","session":"s1"\#(when)\#(answered),"component":{"id":"\#(id)","type":"approval","title":"Connect Stripe","waits":"owner"\#(g)\#(more)}}"#
}

/// KIFF's draft as `GET /v1/me/agent-drafts/{id}` answers it, its Card with KIFF's own lines.
let approvalDraftAnswer = #"""
{"id":"drf_s1","agent_id":"refunds-acme","status":"draft","version":"v3","label":"Refunds assistant","future_field":{"anything":1},
 "cards":[{"lines":["Refund a payment: up to €100 each","list charges","€1,000 in total a day","20 calls a day"],
  "grants":[
   {"action":"stripe__create_refund","title":"Refund a payment","per_action_max":[{"quantity":"sum(amount)","max":10000,"unit":"EUR","scale":2}]},
   {"action":"stripe__list_charges"}],
  "aggregates":[{"quantity":"sum(amount)","limit":100000,"window":"calendar_day","unit":"EUR","scale":2},
                {"quantity":"count","limit":20,"window":"calendar_day"}]}]}
"""#

private func draft(_ json: String) throws -> AccountClient.Draft {
    try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
}

private func grant(_ json: String) throws -> AppConnections.Grant {
    try AccountClient.decoder.decode(AppConnections.Grant.self, from: Data(json.utf8))
}

let coachApprovalTests: [Test] = [
    // planque's connect line may name the app alone ("Connect Stripe. …"): the taf is named by tafs cloud's own words on the card,
    // its `text` ("Approve to connect Stripe for Refunds."), drawn while the card waits whether or not the grant was read.
    Test("a waiting connect card draws tafs cloud's title and text, which names the taf, above planque's line, a grant read or not") {
        let contract = try String(contentsOf: URL(fileURLWithPath: ".shared/contracts/coach-conversation.json"), encoding: .utf8)
        try expect(contract.contains(#""title": "Connect Stripe""#) && contract.contains(#""text": "Approve to connect Stripe for Refunds.""#),
                   "the contract's connect card: its title names the app, its text the taf")
        let card = try String(contentsOf: URL(fileURLWithPath: "Sources/App/coach/SetupApprovalCard.swift"), encoding: .utf8)
        guard let asked = card.range(of: "@ViewBuilder private var asked: some View {") else { throw Failure(description: "the card's words") }
        let body = String(card[asked.upperBound...].prefix(1200))
        guard let text = body.range(of: "if let text = card.text {"), let grant = body.range(of: "GrantWords(") else {
            throw Failure(description: "the card's text and planque's line")
        }
        try expect(text.lowerBound < grant.lowerBound, "tafs cloud's text is drawn before planque's line")
        // tafs cloud's own title, "Connect {app} to {taf}" on a waiting connect card, heads it, before its text and planque's line.
        guard let title = body.range(of: "if let title = card.title {") else { throw Failure(description: "the card's title") }
        try expect(title.lowerBound < text.lowerBound, "tafs cloud's title heads the card")
        // Drawn on its own, never only while no grant is read: the text names the taf when planque's line doesn't.
        let before = String(body[..<text.lowerBound])
        try expect(!before.contains("grant == nil") && !before.contains("if grant"), "the text isn't held back once the grant is read")
    },

    Test("a re-ask's Approve place says it can't be approved here, whatever this Mac signs; any other says another device") {
        try expectEqual(ApprovalLines.approvePlaceKey(reask: true, canApprove: false), "approval.ask_cant_approve_here")
        try expectEqual(ApprovalLines.approvePlaceKey(reask: true, canApprove: true), "approval.ask_cant_approve_here")
        try expectEqual(ApprovalLines.approvePlaceKey(reask: false, canApprove: false), "approval.device_can_not_approve_approve")
        try expectEqual(ApprovalLines.approvePlaceKey(reask: false, canApprove: true), nil)
        // A taf with no app says to approve it on the phone, whose own Coach offers Approve; never where this Mac approves.
        try expectEqual(ApprovalLines.approvePlaceKey(reask: false, canApprove: false, onPhone: true), "approval.device_can_not_approve_phone")
        try expectEqual(ApprovalLines.approvePlaceKey(reask: false, canApprove: true, onPhone: true), nil)
        try expectEqual(ApprovalLines.approvePlaceKey(reask: true, canApprove: false, onPhone: true), "approval.ask_cant_approve_here")
        // Both lines are the app's words, in English and in every language the app speaks.
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(words("approval.ask_cant_approve_here"), "This request can't be approved here. You can decline it.")
    },
    Test("an approval's grant, draft, signs and settled answer read as tafs cloud sends them, leniently", awaiting: {
        let fixture = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/coach-conversation.json"))
        guard let root = try JSONSerialization.jsonObject(with: fixture) as? [String: Any], let answer = root["answer"] else {
            throw Failure(description: "coach-conversation.json has no answer")
        }
        let read = try JSONDecoder().decode(Thread.Page.self, from: try JSONSerialization.data(withJSONObject: answer))
        let connect = read.cards.first { $0.type == "approval" }
        try expectEqual(connect?.grant, "grt_1")
        try expectEqual(connect.flatMap { ApprovalLines.answer($0) }, .approved)
        let marked = try card(approval("a1", answer: #"{"state":"answered","words":"Approved","answer":"connected"}"#,
                                       #","draft":"drf_s1","signs":{"card":false,"words":"Its Card: you approve it next","takes":"tap"}"#))
        try expectEqual(marked.draft, "drf_s1")
        try expectEqual(marked.signs, Thread.Card.Signs(card: false, words: "Its Card: you approve it next", takes: "tap"))
        try expectEqual(marked.stored, "connected")
        // A mark of another shape is no mark, never the card unread.
        let odd = try card(approval("a2", #","signs":{"card":"yes","words":7},"draft":3"#))
        try expectEqual(odd.signs, Thread.Card.Signs(card: nil, words: nil, takes: nil))
        let unseen = try card(approval("a4", #","signs":{"card":false,"words":"\u200b\u2060","takes":"tap"}"#))
        try expectEqual(unseen.signs?.words, nil)
        // A done connection's words and the wider line: words that draw nothing are none, so neither stands in blank.
        let unseenDone = try card(approval("a5", #","connection":{"done":true,"words":"\u200b"}"#))
        try expectEqual(unseenDone.connectionWords, nil)
        let unseenWider = try card(approval("a6", #","wider":{"words":"\u2060\ufeff"}"#))
        try expectEqual(unseenWider.widerWords, nil)
        try expectEqual(odd.draft, nil)
        let unmarked = try card(approval("a3", grant: nil, #","signs":"tap""#))
        try expectEqual(unmarked.signs, nil)
        try expectEqual(unmarked.grant, nil)
    }),
    Test("a refused or failed approval never reads approved: tafs cloud's settled answer first, else its exact English", awaiting: {
        func read(_ answer: String) throws -> ApprovalLines.Answer? { ApprovalLines.answer(try card(approval("a", answer: answer))) }
        try expectEqual(try read(#"{"state":"answered","words":"Approved","answer":"approved"}"#), .approved)
        try expectEqual(try read(#"{"state":"answered","words":"Approved","answer":"connected"}"#), .approved)
        try expectEqual(try read(#"{"state":"answered","words":"Already approved","answer":"already approved: signed before"}"#), .alreadyApproved)
        try expectEqual(try read(#"{"state":"answered","words":"Declined","answer":"declined"}"#), .declined)
        // tafs cloud's line for the owner, whole, when its settled answer says it failed.
        try expectEqual(try read(#"{"state":"answered","words":"Stripe refused this request: the tool name is taken.","answer":"failed: tool_name_taken"}"#),
                        .failed(refused: "Stripe refused this request: the tool name is taken."))
        // Words that say approved never outweigh a settled failure, nor an answer this build doesn't know.
        try expectEqual(try read(#"{"state":"answered","words":"Approved","answer":"failed: no"}"#), .failed(refused: "Approved"))
        try expectEqual(try read(#"{"state":"answered","words":"Approved","answer":"maybe"}"#), .failed(refused: nil))
        // Words alone: only tafs cloud's exact English.
        try expectEqual(try read(#"{"state":"answered","words":"Approved"}"#), .approved)
        try expectEqual(try read(#"{"state":"answered","words":"Declined"}"#), .declined)
        try expectEqual(try read(#"{"state":"answered","words":"Approuvé"}"#), .failed(refused: nil))
        try expectEqual(try read(#"{"state":"answered","words":"Approved · it didn't go through: Stripe said no"}"#), .failed(refused: nil))
        // Written past, or no answer: none.
        try expectEqual(try read(#"{"state":"wrote","words":"Approved"}"#), nil)
        try expectEqual(ApprovalLines.answer(try card(approval("a"))), nil)
    }),
    Test("a card tafs cloud answered itself (asked again, rules first) reads as its note alone: never approved, never failed, never declinable", awaiting: {
        func read(_ answer: String) throws -> Thread.Card { try card(approval("a", answer: answer)) }
        let again = try read(#"{"state":"answered","words":"Coach is asking for Qonto again, for this taf.","answer":"asked again"}"#)
        try expectEqual(ApprovalLines.answer(again), .noted("Coach is asking for Qonto again, for this taf."))
        // Even with planque's grant failed or pending, the note wins: no failure line, no Approve, no grant text.
        let failedGrant = try grant(#"{"id":"g_stripe","status":"failed","status_words":"You're already signed in: no second sign-in.","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.state(again, grant: failedGrant), .noted("Coach is asking for Qonto again, for this taf."))
        try expect(!ApprovalLines.state(again, grant: failedGrant).isFailure, "never a failure")
        try expect(!ApprovalLines.declinable(again, ApprovalLines.state(again, grant: failedGrant), replaced: false, grant: failedGrant), "nothing to decline")
        try expectEqual(ApprovalLines.failedLine(again, ApprovalLines.state(again, grant: failedGrant), try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))), nil)
        let rules = try read(#"{"state":"answered","words":"Coach asked for the rules first.","answer":"rules first"}"#)
        try expectEqual(ApprovalLines.state(rules, grant: nil), .noted("Coach asked for the rules first."))
        // No note: none drawn, still never a failure.
        try expectEqual(ApprovalLines.state(try read(#"{"state":"answered","words":" ","answer":"asked again"}"#), grant: nil), .noted(nil))
    }),
    Test("where an approval stands: its answer, else planque's state for its grant, in planque's words; then its eyebrow", awaiting: {
        let waiting = try card(approval("a"))
        try expectEqual(ApprovalLines.state(waiting, grant: nil), .needsYou)
        let failed = try grant(#"{"id":"g_stripe","status":"failed","status_words":"Stripe refused the tool name","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.state(waiting, grant: failed), .failed("Stripe refused the tool name"))
        try expectEqual(ApprovalLines.failedLine(waiting, .failed("Stripe refused the tool name"), words), "It didn't go through: Stripe refused the tool name")
        try expectEqual(ApprovalLines.failedLine(waiting, .failed(nil), words), "It didn't go through. Nothing was connected.")
        try expectEqual(ApprovalLines.requestRefused(.failed(nil), grant: failed), true)
        try expectEqual(ApprovalLines.requestRefused(.needsYou, grant: failed), false)
        let approved = try card(approval("a", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#))
        try expectEqual(ApprovalLines.state(approved, grant: failed), .failed("Stripe refused the tool name"))
        try expectEqual(ApprovalLines.state(approved, grant: nil), .done)
        // Decline as the iPad's: waiting or failed, answered too, but not replaced or refused by planque.
        let disconnected = try grant(#"{"id":"g_stripe","status":"disconnected","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.declinable(approved, ApprovalLines.state(approved, grant: disconnected), replaced: false, grant: disconnected), true)
        try expectEqual(ApprovalLines.declinable(approved, ApprovalLines.state(approved, grant: failed), replaced: false, grant: failed), false)
        try expectEqual(ApprovalLines.declinable(approved, .done, replaced: false, grant: nil), false)
        try expectEqual(ApprovalLines.declinable(waiting, .needsYou, replaced: false, grant: nil), true)
        try expectEqual(ApprovalLines.declinable(waiting, .needsYou, replaced: true, grant: nil), false)
        try expectEqual(ApprovalLines.eyebrow(.done, replaced: false, words).0, "Approved")
        try expectEqual(ApprovalLines.eyebrow(.needsYou, replaced: false, words).1, .amber)
        try expectEqual(ApprovalLines.eyebrow(.failed(nil), replaced: false, words).1, .no)
        try expectEqual(ApprovalLines.eyebrow(.done, replaced: true, words).1, .dim)
    }),
    Test("a newer request for the same connection replaces an earlier one, which folds as history", awaiting: {
        let thread = try page([
            approval("a1", at: "2026-11-20T10:00:00Z", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#),
            approval("a0", at: "2026-11-20T09:00:00Z"),
            #"{"key":"s1#in","session":"s1","at":"2026-11-20T12:00:00Z","component":{"id":"in","type":"sign_in","grant":"g_stripe","waits":"owner"}}"#,
            approval("a2", at: "2026-11-20T11:00:00Z"),
            approval("other", grant: "g_qonto", at: "2026-11-20T08:00:00Z"),
            approval("bare", grant: nil, at: "2026-11-20T07:00:00Z"),
        ])
        let cards = thread.cards
        try expectEqual(cards.map { thread.replaced($0) }, [true, true, false, false, false, false])
        try expectEqual(ApprovalLines.replacedLine(cards[0], words), "Approved · Coach asked for more below")
        try expectEqual(ApprovalLines.replacedLine(cards[1], words), "Coach changed this request: see below")
        let declined = try card(approval("d", answer: #"{"state":"answered","words":"Declined"}"#))
        try expectEqual(ApprovalLines.replacedLine(declined, words), "Declined · Coach asked again below")
        // With no time, the later place in the chat is the newer.
        let untimed = try page([approval("u1"), approval("u2")])
        try expectEqual(untimed.cards.map { untimed.replaced($0) }, [true, false])
    }),
    Test("a refused card folds once a later card signed its draft, with two apps; a decline, another failure or another draft keeps it") {
        // As tafs cloud serves them: the first app's card refused while the other app waited, the second's for the same draft.
        func first(_ later: String, draft: String = "drf_1") throws -> Bool {
            let thread = try page([
                approval("first", grant: "g1", at: "2026-12-23T12:09:00Z",
                         answer: #"{"state":"answered","words":"Genehmigen · hat nicht geklappt","answer":"failed: the other app waits"}"#, #","draft":"drf_1""#),
                approval("second", grant: "g2", at: "2026-12-23T12:20:00Z",
                         answer: #"{"state":"answered","words":"Genehmigt","answer":"# + later + "}", #","draft":""# + draft + #"""#),
            ])
            let card = thread.cards[0]
            let replaced = thread.replaced(card)
            // Folded, it offers no Decline.
            try expectEqual(ApprovalLines.declinable(card, ApprovalLines.state(card, grant: nil), replaced: replaced, grant: nil), !replaced)
            return replaced
        }
        try expect(try first(#""approved""#), "signed on the second card")
        try expect(try first(#""already approved: the draft is signed""#), "already signed")
        try expect(try !first(#""declined""#), "declined: nothing is signed")
        try expect(try !first(#""failed: again""#), "failed again: nothing is signed")
        try expect(try !first(#""approved""#, draft: "drf_2"), "another draft says nothing of it")
        // The second app connected, its Card still a draft ("Next, its Card."): nothing is signed, so the first keeps Decline.
        try expect(try !first(#""connected""#), "connected isn't a signature")
        // A card that went through is never folded by a later one for its draft: only by its own connection.
        let both = try page([
            approval("a", grant: "g1", at: "2026-12-23T12:09:00Z", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#, #","draft":"drf_1""#),
            approval("b", grant: "g2", at: "2026-12-23T12:20:00Z", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#, #","draft":"drf_1""#),
        ])
        try expectEqual(both.cards.map { both.replaced($0) }, [false, false])
    },
    Test("a card this Mac hasn't read is being read, then couldn't be read a minute after it was first drawn here or once its read failed") {
        let drawn = Date(timeIntervalSince1970: 1_798_000_000)
        // The card's own time is an hour earlier: opened now, it's being read, never unreadable at once.
        let hourOld = ISO8601DateFormatter().string(from: drawn.addingTimeInterval(-3600))
        let open = try card(approval("a", at: hourOld))
        try expectEqual(ApprovalLines.reading(open, read: .unread, since: drawn, now: drawn.addingTimeInterval(1)), .reading)
        try expectEqual(ApprovalLines.reading(open, read: .unread, since: drawn, now: drawn.addingTimeInterval(59)), .reading)
        // A minute after it was first drawn here.
        try expectEqual(ApprovalLines.reading(open, read: .unread, since: drawn, now: drawn.addingTimeInterval(60)), .notRead)
        // Try again starts the minute again.
        let again = drawn.addingTimeInterval(120)
        try expectEqual(ApprovalLines.reading(open, read: .unread, since: again, now: again.addingTimeInterval(5)), .reading)
        // A failed read, at once.
        try expectEqual(ApprovalLines.reading(open, read: .failed, since: drawn, now: drawn.addingTimeInterval(1)), .notRead)
        // Read: what's next is the card's.
        try expectEqual(ApprovalLines.reading(open, read: .read, since: drawn, now: drawn.addingTimeInterval(600)), nil)
        // Answered: nothing to say.
        let answered = try card(approval("c", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#))
        try expectEqual(ApprovalLines.reading(answered, read: .unread, since: drawn, now: drawn.addingTimeInterval(600)), nil)
    },
    Test("a card whose Card is what's left waits for tafs cloud's mark: no app, or an app not connected; a false mark is an answer") {
        let noMark = try card(approval("n", grant: nil, #","draft":"d1""#))
        try expect(ApprovalLines.awaitsMark(noMark, connected: nil), "no app, no mark: being read")
        let app = try card(approval("g", grant: "g1", #","draft":"d1""#))
        try expect(ApprovalLines.awaitsMark(app, connected: false), "an app not connected, no mark")
        try expect(!ApprovalLines.awaitsMark(app, connected: true), "connected: the phone's connection step decides")
        let marked = try card(approval("m", grant: nil, #","draft":"d1","signs":{"card":false,"takes":"none"}"#))
        try expect(!ApprovalLines.awaitsMark(marked, connected: nil), "a mark that says false is an answer")
        try expect(!ApprovalLines.awaitsMark(try card(approval("p", grant: nil)), connected: nil), "no draft: no Card to mark")
    },
    Test("KIFF's draft reads with KIFF's own lines and its title; a Card with terms and none leaves the draft unread", awaiting: {
        let d = try draft(approvalDraftAnswer)
        try expectEqual(d.confirmed, false)
        try expectEqual(d.signed, false)
        try expectEqual(d.cardTitle(words), "Refunds assistant's Card")
        try expectEqual(d.lines(), ["Refund a payment: up to €100 each", "list charges", "€1,000 in total a day", "20 calls a day"])
        let own = try draft(#"{"id":"d","agent_id":"a","status":"claimed","version":"1","cards":[{"lines":["Refund up to €50"],"grants":[{"action":"x"}]}]}"#)
        try expectEqual(own.signed, true)
        try expectEqual(own.lines(), ["Refund up to €50"])
        // Each Card's lines are its own, in the draft's order, whatever its grants and totals hold: never worded here.
        let two = try draft(#"""
        {"id":"d","agent_id":"a","status":"confirmed","version":"1","label":"  ","cards":[
          {"on_exceed":"owner","lines":["Pay: up to 3 each; more asks you first","Each call asks you first"],
           "grants":[{"action":"pay","title":"Pay","per_action_max":[{"quantity":"count","max":3}]}],
           "aggregates":[{"quantity":"count","limit":0,"window":"calendar_day"},{"quantity":"sum(amount)","limit":3000,"window":"lifetime"}]},
          {"lines":["Write customers"],"grants":[{"action":"stripe__write_customers","title":"write stripe api data"}]}]}
        """#)
        try expectEqual(two.cardLines(), [["Pay: up to 3 each; more asks you first", "Each call asks you first"], ["Write customers"]])
        try expectEqual(two.lines(), ["Pay: up to 3 each; more asks you first", "Each call asks you first", "Write customers"])
        try expectEqual(two.cardTitle(words), "The taf's Card")
        // No `lines` from KIFF, or an empty list: no lines at all, never the app's own words for its grants and totals; and
        // since those Cards have terms, the draft is unread: never drawn, and its Approve never offered.
        let unworded = try draft(#"""
        {"id":"d","agent_id":"a","status":"draft","version":"1","cards":[
          {"on_exceed":"owner","grants":[{"action":"pay","title":"Pay","per_action_max":[{"quantity":"sum(amount)","max":500,"unit":"EUR","scale":2}]}],
           "aggregates":[{"quantity":"count","limit":5,"window":"rolling_1h"}]},
          {"lines":[],"grants":[{"action":"stripe__list_charges"}]}],
         "retires":[{"id":"c9","current":{"grants":[{"action":"files.delete","title":"Delete files"}]}}]}
        """#)
        try expectEqual(unworded.cardLines(), [[], []])
        try expectEqual(unworded.lines(), [])
        try expectEqual(unworded.retires?.first.flatMap { $0.current }.map { AccountClient.Draft.lines(of: $0) }, [])
        try expect(unworded.wordsMissing && !unworded.drawable, "Cards with terms and no KIFF lines: unread")
        let signsNow = try card(approval("a", #","draft":"d","signs":{"card":true}"#))
        try expect(!ApprovalLines.drawsDraft(signsNow, unworded), "not drawn")
        try expect(ApprovalLines.drawsDraft(signsNow, d), "KIFF's worded draft is drawn")
        // Approve is offered only on a version drawn, and an unread draft draws none (as `CoachModel.cardStepOffered`).
        func offered(_ read: AccountClient.Draft) -> Bool {
            SetupApproval.offered(connected: true, cardNext: true, draft: read.id, shownDraft: read.wordsMissing ? nil : read.version)
        }
        try expectEqual(offered(d), true)
        try expectEqual(offered(unworded), false)
    }),
    Test("an approval's draft is read as the session, never signed: GET /v1/me/agent-drafts/{id}, its id escaped", awaiting: {
        let transport = CannedTransport([(200, approvalDraftAnswer), (404, #"{"error":"not_found"}"#)])
        let client = AccountClient(transport: transport, session: session)
        let read = try await client.draft(id: "drf s/1")
        try expectEqual(read.id, "drf_s1")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/me/agent-drafts/drf%20s%2F1")
        try expectEqual(transport.sent[0].headers["Authorization"], "Bearer tok")
        try expectEqual(transport.sent[0].headers["KIFF-Device-Signature"], nil)
        try expect(transport.sent[0].body.isEmpty, "a read has no body")
        let gone = try? await client.draft(id: "drf_gone")
        try expect(gone == nil, "a draft KIFF doesn't give is not read")
    }),
    Test("tafs cloud's words for the Card signed now are drawn above it and apart; none served, none drawn", awaiting: {
        let billing = "Hands its result to Billing"
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"card":true,"words":"Hands its result to Billing"}"#))), billing)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"words":"Hands its result to Billing"}"#))), billing)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"card":true}"#))), nil)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d""#))), nil)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"card":true,"words":"\u200B "}"#))), nil)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"card":false,"words":"Its Card: you approve it next"}"#))), nil)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","signs":{"card":true,"words":"Hands its result to Billing"}"#))), nil)
        let long = String(repeating: "x", count: ApprovalLines.cardNowWordsCap + 40)
        try expectEqual(ApprovalLines.cardNowWords(try card(approval("a", #","draft":"d","signs":{"card":true,"words":"\#(long)"}"#)))?.count, ApprovalLines.cardNowWordsCap)
        // Above the Card and outside its box: drawn before `drawn(draft)`, plain text; nothing signed reads it.
        let view = try String(contentsOfFile: "Sources/App/coach/SetupApprovalCard.swift", encoding: .utf8)
        guard let words = view.range(of: "if let said = ApprovalLines.cardNowWords(card) {"),
              let box = view.range(of: "drawn(draft)", range: words.upperBound..<view.endIndex) else {
            throw Failure(description: "the words aren't drawn before the Card")
        }
        let between = view[words.upperBound..<box.lowerBound]
        // On every approval card: before the card's branches (a taf with no app's, and one whose draft isn't read yet).
        guard let branches = view.range(of: "Group {", range: words.upperBound..<view.endIndex), branches.lowerBound < box.lowerBound else {
            throw Failure(description: "the words are drawn inside one branch, not above them all")
        }
        try expect(between.contains("Text(verbatim: said)") && between.contains("\"approval.card-words\""), "plain text, with its id")
        for signer in ["Sources/Core/coach/SignCheck.swift", "Sources/Core/coach/SetupApproval.swift"] {
            try expect(!(try String(contentsOfFile: signer, encoding: .utf8)).contains("signs?.words"), "\(signer) never reads the words")
        }
    }),
    Test("an approval's Card is drawn where it's read; a Card next is said only where it comes next", awaiting: {
        let d = try draft(approvalDraftAnswer)
        let signsNow = try card(approval("a", #","draft":"drf_s1","signs":{"card":true}"#))
        try expectEqual(ApprovalLines.drawsDraft(signsNow, d), true)
        try expectEqual(ApprovalLines.drawsDraft(signsNow, nil), false)
        let nextNoWords = try card(approval("a", #","draft":"drf_s1","signs":{"card":false}"#))
        try expectEqual(ApprovalLines.drawsDraft(nextNoWords, d), false)
        // A taf with no Card (the look on the Mac, 23 Dec: "it has no Card"): no empty "…'s Card" box under that line.
        let none = try draft(#"{"id":"drf_n","agent_id":"dinner","status":"draft","version":"1","cards":[]}"#)
        try expectEqual(ApprovalLines.drawsDraft(signsNow, none), false)
        // An app's first sign-in has no draft: tafs cloud's words for the Card next, and only then.
        let first = try card(approval("a", #","signs":{"card":false,"words":"Its Card: you approve it next"}"#))
        let read = try grant(#"{"id":"g_stripe","status":"pending","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.cardNextWords(first, grant: read), "Its Card: you approve it next")
        // Not until planque's grant for it is read, as the iPad's `grant != nil`.
        try expectEqual(ApprovalLines.cardNextWords(first, grant: nil), nil)
        try expectEqual(ApprovalLines.cardNextWords(try card(approval("a", #","signs":{"card":true,"words":"Its Card"}"#)), grant: read), nil)
        try expectEqual(ApprovalLines.cardNextWords(try card(approval("a", #","draft":"d","signs":{"card":false,"words":"Its Card"}"#)), grant: read), nil)
        try expectEqual(ApprovalLines.cardNextWords(try card(approval("a", #","connection":{"done":true,"words":"Stripe is connected"},"signs":{"words":"Its Card"}"#)), grant: read), nil)
    }),
    Test("an answered approval reads as one line: the Card it signed, else Coach's title, else the vendor", awaiting: {
        let confirmed = try draft(approvalDraftAnswer.replacingOccurrences(of: #""status":"draft""#, with: #""status":"confirmed""#))
        let approved = try card(approval("a", answer: #"{"state":"answered","words":"Approved","answer":"approved"}"#, #","draft":"drf_s1""#))
        try expectEqual(ApprovalLines.outcome(approved, .done, grant: nil, draft: confirmed, words), "Approved · Refunds assistant's Card")
        try expectEqual(ApprovalLines.signedLines(.done, draft: confirmed).first, "Refund a payment: up to €100 each")
        try expectEqual(ApprovalLines.outcome(approved, .done, grant: nil, draft: nil, words), "Approved · Connect Stripe")
        let already = try card(approval("a", answer: #"{"state":"answered","words":"Already approved","answer":"already approved"}"#))
        try expectEqual(ApprovalLines.outcome(already, .done, grant: nil, draft: nil, words), "Already approved · Connect Stripe")
        let declined = try card(approval("a", answer: #"{"state":"answered","words":"Declined"}"#))
        try expectEqual(ApprovalLines.outcome(declined, .declined, grant: nil, draft: confirmed, words), "Declined · Connect Stripe")
        try expectEqual(ApprovalLines.signedLines(.declined, draft: confirmed), [])
        // No title: the Card drafted, else the vendor as people say it.
        let untitled = try card(#"{"key":"k","answer":{"state":"answered","words":"Approved"},"component":{"id":"a","type":"approval","service":"mcp.stripe.com","grant":"g"}}"#)
        try expectEqual(ApprovalLines.outcome(untitled, .done, grant: nil, draft: nil, words), "Approved · signed in to Stripe")
        let connected = try grant(#"{"id":"g","status":"connected","vendor":"Stripe","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.outcome(untitled, .done, grant: connected, draft: nil, words), "Approved · Stripe is connected")
        try expectEqual(ApprovalLines.connectionLine(untitled, grant: connected, words), "Stripe is connected")
        let listed = try grant(#"{"id":"g","status":"listed","vendor":"Stripe","request":{"server":"mcp.stripe.com","agent":"a"}}"#)
        try expectEqual(ApprovalLines.connectionLine(untitled, grant: listed, words), "Signed in at Stripe · reading what it offers")
        try expectEqual(ApprovalLines.connectionLine(untitled, grant: nil, words), nil)
    }),
    Test("this Mac never builds an approval's answer: Decline is the only one, and a drive's card is never declined or drawn as a question", awaiting: {
        let transport = CannedTransport([(200, "{}")])
        let client = CloudClient(transport: transport, session: session)
        try await client.decline(try card(approval("a")), in: "taf-coach")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[0].body), ["answer": "declined", "session": "s1"])
        let drive = try card(#"{"key":"s1#d","session":"s1","component":{"id":"d","type":"drive","text":"Open your refunds and approve the first one","waits":"owner"}}"#)
        try expectEqual(drive.waitsForPerson, true)
        try expectEqual(drive.drawsAsChoice, false)
        try expectEqual(drive.grants, false)
        let declinedDrive: Void? = try? await client.decline(drive, in: "taf-coach")
        try expect(declinedDrive == nil, "a drive's card is never answered here")
        try expectEqual(transport.sent.count, 1)
        let confirm = try card(#"{"key":"s1#c","component":{"id":"c","type":"confirm","title":"Go on?","waits":"owner"}}"#)
        try expectEqual(confirm.drawsAsChoice, true)
    }),
    Test("an app event card's only answer here is Not now, sent as declined: approving it is the phone's", awaiting: {
        let transport = CannedTransport([(200, "{}")])
        let client = CloudClient(transport: transport, session: session)
        let event = try card(#"{"key":"s1#ae","session":"s1","component":{"id":"ae","type":"app_event","taf_id":"taf-1","version":2,"trigger":"trg_event_1"}}"#)
        try expect(event.appEvent != nil, "read as an app event")
        try expectEqual(event.grants, false)
        try await client.decline(event, in: "taf-coach")
        try expectEqual(try JSONDecoder().decode([String: String].self, from: transport.sent[0].body), ["answer": "declined", "session": "s1"])
    }),
    Test("KIFF's own Card lines and the Card's label are drawn through visible: a direction override can't reorder a cap", awaiting: {
        let d = try draft(#"{"id":"d","agent_id":"a","status":"draft","version":"1","label":"Refunds\u202e","cards":[{"lines":["Refund up to \u202e05€ each"],"grants":[{"action":"x"}]}]}"#)
        try expectEqual(d.lines(), ["Refund up to 05€ each"])
        try expect(!d.cardTitle(words).unicodeScalars.contains { $0.value == 0x202E }, "the label's override is gone")
    }),
]
