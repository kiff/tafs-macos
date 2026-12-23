import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

private let held = #"""
{"exceptions":[
  {"id":"exc_1","subject":"agent_refunds","action":"stripe.refund","entity_id":"e1","status":"held",
   "title":"Refund a payment","reason_text":"€640 is over its €500 limit.","taf_about":"Dispute #4825","taf_reason":42,
   "breaches":[],"next_steps":["return first"],"can_approve_once":false,
   "created_at":"2026-11-14T18:00:00Z","expires_at":"2026-11-14T19:00:00.500Z","accounting_version":3},
  {"id":"exc_2","subject":"a","action":"b","created_at":"2026-11-14T18:00:00Z","title":"  "}
]}
"""#

private func client(_ answers: [(Int, String)], signMessage: ((String) throws -> String)? = { _ in "SIG" }) -> (AccountClient, CannedTransport) {
    let transport = CannedTransport(answers)
    return (AccountClient(transport: transport, session: session, signMessage: signMessage), transport)
}

private func calls() async throws -> [HeldCall] {
    try await client([(200, held)]).0.heldCalls()
}

private func refusal(_ body: @autoclosure () async throws -> Void, is code: String) async throws {
    do { try await body(); throw Failure(description: "it was sent") } catch let error as KIFFError {
        try expectEqual(error, .refused(status: 0, code: code))
    }
}

let approvalsHeldTests: [Test] = [
    Test("installing a version answers Coach's held install of it: KIFF's own record, the taf's id and version exactly, Coach's call only") {
        func held(_ id: String, subject: String = "setup-acme", taf: String = "depl_1", n: String = "2", extra: String = "") throws -> HeldCall {
            let body = #"{"exceptions":[{"id":"\#(id)","subject":"\#(subject)","action":"version_install","created_at":"2026-12-05T17:00:00Z","accounting_version":1,"reason_text":"Coach asks before it installs.","arguments":{"taf":"\#(taf)","n":\#(n),"tafs_op":"op"},"details":["taf: \#(taf)"]\#(extra)}]}"#
            return try client([]).0.heldRead(Data(body.utf8)).calls[0]
        }
        let coachs = try held("h1")
        try expectEqual(coachs.install, HeldCall.Install(taf: "depl_1", n: 2))
        try expectEqual(HeldCall.coachInstall(in: [coachs], coach: "setup-acme", taf: "depl_1", n: 2)?.id, "h1")
        try expect(HeldCall.coachInstall(in: [coachs], coach: "setup-acme", taf: "depl_9", n: 2) == nil, "another taf")
        try expect(HeldCall.coachInstall(in: [coachs], coach: "setup-acme", taf: "depl_1", n: 3) == nil, "another version")
        try expect(HeldCall.coachInstall(in: [coachs], coach: "setup-acme", taf: "DEPL_1", n: 2) == nil, "the id exactly")
        try expect(HeldCall.coachInstall(in: [coachs], coach: nil, taf: "depl_1", n: 2) == nil, "without Coach's agent, nothing")
        try expect(HeldCall.coachInstall(in: [try held("h2", subject: "refunds-acme")], coach: "setup-acme", taf: "depl_1", n: 2) == nil,
                   "another agent's call of the same shape")
        try expect(HeldCall.coachInstall(in: [try held("h3", extra: #","arguments_unavailable":true"#)], coach: "setup-acme", taf: "depl_1", n: 2) == nil,
                   "one read only in part stays")
        try expect(try held("h4", n: #""two""#).install == nil, "no version: an ordinary held call")
        // Coach's agent comes from tafs cloud's /v1/setup.
        let coach = try JSONDecoder().decode(Coach.self, from: Data(#"{"id":"taf-setup","name":"Setup","kiff_agent":"setup-acme"}"#.utf8))
        try expectEqual(coach.kiffAgent, "setup-acme")
        try expect(try JSONDecoder().decode(Coach.self, from: Data(#"{"id":"t","name":"S"}"#.utf8)).kiffAgent == nil, "older tafs cloud")
    },
    Test("a held call partly read is listed and can be refused, never approved or allowed: KIFF's own fields only") {
        func one(_ fields: String) throws -> HeldCall {
            // KIFF's why, unless the case sends its own: a hold with none is refused only on its own (below).
            let reason = fields.contains(#""reason_text""#) ? "" : #","reason_text":"Over 5 a day.""#
            let body = #"{"exceptions":[{"id":"h","subject":"a","action":"door_send","created_at":"2026-12-05T11:00:00Z","accounting_version":1,"breaches":[{"outcome":"limit_reached"}]"# + reason + fields + "}]}"
            let read = try client([]).0.heldRead(Data(body.utf8))
            guard let call = read.calls.first else { throw Failure(description: "\(fields) was left out") }
            return call
        }
        // Whole: every field KIFF sent reads, and Details came with the arguments.
        let whole = try one(#","allowable":true,"summary":"Send a reply","reason_text":"Over 5 a day.","amount_text":"€5","arguments":{"to":"a@example.com"},"details":["To: a@example.com"],"mail":{"to":["a@example.com"]},"expires_at":"2026-12-05T11:10:00Z""#)
        try expect(!whole.partlyRead, "whole")
        try expect(HoldAllow.allowable(whole), "a whole hold can be allowed")
        // The recipient missing: arguments with no details, written generically, with no tool's own field.
        let noDetails = try one(#","arguments":{"to":"a@example.com"}"#)
        try expect(noDetails.partlyRead, "arguments without details")
        try expect(!HoldAllow.allowable(noDetails), "never allowed from now on")
        // Each field KIFF sent that doesn't read.
        for fields in [#","summary":7"#, #","reason_text":{"a":1}"#, #","amount_text":5"#, #","details":"To: a""#,
                       #","details":[{"line":1}]"#, #","mail":"a@example.com""#] {
            try expect(try one(fields).partlyRead, fields)
        }
        let badBreach = try client([]).0.heldRead(Data(#"{"exceptions":[{"id":"h","subject":"a","action":"b","created_at":"2026-12-05T11:00:00Z","breaches":[{"rule":1}]}]}"#.utf8)).calls.first
        try expect(badBreach?.partlyRead == true, "a breach entry that doesn't read")
        // Arguments that aren't an object would show no Details, even with KIFF's details read: refuse only.
        for arguments in [#"["a"]"#, #""to a""#, "7"] {
            try expect(try one(#","arguments":\#(arguments),"details":["To: a"]"#).partlyRead, "arguments \(arguments)")
        }
        // KIFF saying the arguments can't be shown counts; saying they can doesn't.
        try expect(try one(#","arguments_unavailable":true"#).partlyRead, "arguments_unavailable")
        try expect(!(try one(#","arguments_unavailable":false"#).partlyRead), "arguments_unavailable false")
        // A value that isn't a Boolean isn't taken as "available": it counts, as on Windows.
        for value in [#""yes""#, "1", "{}"] {
            try expect(try one(#","arguments_unavailable":\#(value)"#).partlyRead, "arguments_unavailable \(value)")
        }
        try expect(!(try one(#","arguments_unavailable":null"#).partlyRead), "null is not sent")
        // An amount that doesn't read leaves the card with none: refuse only.
        try expect(try one(#","parameters":{"amount":"12.50"},"parameter_units":{"amount":{"unit":"EUR","scale":2}}"#).partlyRead, "a string amount")
        try expect(try one(#","parameters":{"amount":1250},"parameter_units":{"amount":{"unit":"EUR"}}"#).partlyRead, "a unit with no scale")
        try expect(!(try one(#","parameters":{"amount":1250},"parameter_units":{"amount":{"unit":"EUR","scale":2}}"#).partlyRead), "a whole amount")
        // A number too big for the decoder is that call's alone: it's refuse only, and the list still reads.
        try expect(try one(#","parameters":{"amount":1e400},"parameter_units":{"amount":{"unit":"EUR","scale":2}}"#).partlyRead, "1e400")
        try expect(try one(#","parameters":{"amount":12.5}"#).partlyRead, "not a whole number")
        // The taf's own words never count either way.
        try expect(!(try one(#","taf_about":7,"taf_reason":{"x":1}"#).partlyRead), "the taf's words don't count")
    },
    Test("why a hold is held: KIFF's words, else its first breach's outcome in the shared words, else none; with no words of KIFF's it's refused only") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        func one(_ fields: String) throws -> HeldCall {
            let body = #"{"exceptions":[{"id":"h","subject":"a","action":"door_send","created_at":"2026-12-05T11:00:00Z","accounting_version":1"# + fields + "}]}"
            guard let call = try client([]).0.heldRead(Data(body.utf8)).calls.first else { throw Failure(description: "\(fields) was left out") }
            return call
        }
        // KIFF's own words, first: never its machine reason, nor the outcome's words beside them.
        let said = try one(#","reason_text":"Over its €500 total.","reason":"aggregate_exceeded","breaches":[{"outcome":"limit_reached","reason":"x"}],"askable":true"#)
        try expectEqual(said.reasonLine(words), "Over its €500 total.")
        try expect(!said.partlyRead, "with KIFF's words it can be approved")
        try expect(HeldAsk.offers(said, mayAsk: true), "and asked of the phone")
        // None: KIFF's outcome for the first breach, in the shared words.
        let none = try one(#","breaches":[{"outcome":"limit_reached"},{"outcome":"per_action_exceeded"}],"askable":true"#)
        try expectEqual(none.reasonLine(words), "Over the Card's total")
        try expect(none.partlyRead, "no words of KIFF's: refused only")
        try expect(!HeldAsk.offers(none, mayAsk: true), "never asked of the phone")
        // Each of KIFF's outcomes in its shared words; one they don't name is "Outside the Card", never its code, nor KIFF's
        // machine reason.
        try expectEqual(try one(#","breaches":[{"outcome":"per_action_exceeded"}]"#).reasonLine(words), "Over the Card's limit for one action")
        try expectEqual(try one(#","breaches":[{"outcome":"resource_not_on_card"}]"#).reasonLine(words), "Not one of the Card's resources")
        try expectEqual(try one(#","reason":"limit_reached","breaches":[{"outcome":"something_new","reason":"x"}]"#).reasonLine(words), "Outside the Card")
        // No breach at all: "Outside the Card", as the iPad and Windows, so a held call always says why.
        try expectEqual(try one(#","breaches":[]"#).reasonLine(words), "Outside the Card")
        try expectEqual(try one("").reasonLine(words), "Outside the Card")
        // Over one action and a total, and so not approvable once: the total is what the reason is about.
        let both = #","can_approve_once":false,"breaches":[{"outcome":"per_action_exceeded"},{"outcome":"limit_reached"}]"#
        try expectEqual(try one(both).reasonLine(words), "Over the Card's total")
        // Approvable once, the first breach.
        try expectEqual(try one(#","breaches":[{"outcome":"per_action_exceeded"},{"outcome":"limit_reached"}]"#).reasonLine(words),
                        "Over the Card's limit for one action")
        // Blank or null words are none, and so are words that show nothing once drawn: a direction mark, an isolate pair, a
        // control character.
        for blank in [#""  ""#, #"" \n ""#, "null", #""\u200e""#, #""\u2066\u2069""#, #""\u0007""#] {
            let call = try one(#","reason_text":\#(blank),"breaches":[{"outcome":"limit_reached"}]"#)
            try expect(call.reasonText == nil && call.reasonLine(words) == "Over the Card's total", "blank \(blank)")
            try expect(call.partlyRead, "blank \(blank): refused only")
        }
        // Allowed from now on only with KIFF's words, the breach being one a Card change lifts either way.
        let liftable = #","breaches":[{"outcome":"per_action_exceeded"}],"allowable":true"#
        try expect(HoldAllow.allowable(try one(#","reason_text":"Over its €150 each.""# + liftable)), "with KIFF's words")
        try expect(!HoldAllow.allowable(try one(liftable)), "never without them")
        try expect(!HoldAllow.allowable(try one(#","reason_text":" ""# + liftable)), "nor with blank ones")
        try expect(!HoldAllow.allowable(try one(#","reason_text":"\u200e""# + liftable)), "nor with invisible ones")
        // The sidebar's row and the alert say the same.
        let row = HeldRow(none, tafs: [])
        try expectEqual(row.line(words, time: { _ in "00:27" }), "Over the Card's total")
        try expect(Announcement(none, words: words).body == "Over the Card's total", "the alert's words")
    },
    Test("each held call is read on its own: one this Mac doesn't read is left out and counted, never the others", awaiting: {
        // A daily-count hold, one this Mac can't read (no subject, a time of another shape), and an each-call hold with
        // its approval window and arguments: the two that read stay, each with its own Details.
        let json = #"""
        {"exceptions":[
          {"id":"exc_count","subject":"agent_mail","action":"door_send","status":"held","title":"Send a reply email",
           "reason_text":"Over its 5 a day.","breaches":[{"outcome":"limit_reached"}],
           "created_at":"2026-12-05T11:03:00Z","expires_at":"2026-12-05T11:13:00Z","accounting_version":1},
          {"id":"exc_bad","action":"door_send","created_at":1733396580},
          {"id":"exc_each","subject":"agent_mail","action":"door_send","status":"held","title":"Send a reply email",
           "reason_text":"Asks you before each send.","arguments":{"to":"a@example.com"},
           "created_at":"2026-12-05T11:04:00Z","expires_at":"2026-12-05T11:14:00Z","accounting_version":1}
        ]}
        """#
        let (account, _) = client([(200, json)])
        let read = try account.heldRead(Data(json.utf8))
        try expectEqual(read.calls.map(\.id), ["exc_count", "exc_each"])
        try expectEqual(read.unread, 1)
        try expectEqual(read.calls.map(\.argumentLines.isEmpty), [true, false])
        let fetched = try await account.heldCalls()
        try expectEqual(fetched.map(\.id), ["exc_count", "exc_each"])
        // Needs you's read carries the count of those left out, so it can say so.
        let (again, _) = client([(200, json)])
        let listed = try await again.heldCallsRead()
        try expectEqual(listed.calls.map(\.id), ["exc_count", "exc_each"])
        try expectEqual(listed.unread, 1)
        // Only a body that isn't KIFF's list is unread as a whole.
        do { _ = try account.heldRead(Data(#"{"held":[]}"#.utf8)); throw Failure(description: "it read") } catch let error as KIFFError {
            try expectEqual(error, .unreadable)
        }
    }),
    Test("a held call's arguments are written as every app writes them: every case of the shared contract") {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/held-arguments.json"))
        guard case .object(let file)? = HeldArguments.parse(data), case .list(let cases)? = file["cases"] else { throw Failure(description: "the contract doesn't read") }
        try expect(cases.count >= 4, "the contract has its cases")
        for one in cases {
            guard case .object(let c) = one, case .text(let name)? = c["name"], case .object(let arguments)? = c["arguments"],
                  case .list(let want)? = c["lines"] else { throw Failure(description: "a case doesn't read") }
            let lines = want.compactMap { line -> String? in if case .text(let t) = line { return t } else { return nil } }
            let got = HeldArguments.lines(arguments)
            if got != lines { throw Failure(description: "\(name): got \(got), want \(lines)") }
        }
    },
    Test("a held browser call shows every step under Details, nested below its number, never \"…\"", awaiting: {
        let json = #"""
        {"exceptions":[{"id":"exc_b","subject":"a","action":"browse_act","created_at":"2026-11-27T17:00:00Z",
          "arguments":{"kiff_about":"x","url":"https://example.test/form","steps":[
            {"kind":"fill","selector":"input[name=custname]","value":"Test"},{"kind":"click","text":"Submit order"}]}},
         {"id":"exc_n","subject":"a","action":"b","created_at":"2026-11-27T17:00:00Z","arguments":"not an object"},
         {"id":"exc_z","subject":"a","action":"b","created_at":"2026-11-27T17:00:00Z"}]}
        """#
        let held = try await client([(200, json)]).0.heldCalls()
        try expectEqual(held[0].argumentLines, [
            "steps:", "  1:", "    kind: fill", "    selector: input[name=custname]", "    value: Test",
            "  2:", "    kind: click", "    text: Submit order", "url: https://example.test/form",
        ])
        try expect(!held[0].argumentLines.joined().contains("…") && !held[0].argumentLines.joined().contains("..."), "nothing shortened")
        // Arguments that aren't an object show no Details, and the hold is still read.
        try expectEqual(held[1].argumentLines, [])
        try expect(held[1].hasArguments, "it still has arguments")
        try expectEqual(held[2].argumentLines, [])
    }),
    Test("a number the decoder can't hold in a call's arguments never empties Needs you", awaiting: {
        let json = #"""
        {"exceptions":[{"id":"exc_h","subject":"a","action":"b","created_at":"2026-11-27T17:00:00Z","title":"Pay \"x\"\n",
          "arguments":{"huge":1e400,"small":1e-400,"zero":0e99999999999999999999}},
         {"id":"exc_o","subject":"a","action":"b","created_at":"2026-11-27T17:00:00Z","arguments":null}]}
        """#
        let held = try await client([(200, json)]).0.heldCalls()
        try expectEqual(held.map(\.id), ["exc_h", "exc_o"])
        try expectEqual(held[0].argumentLines, ["huge: 1e400", "small: 1e-400", "zero: 0"])
        try expect(held[0].hasArguments, "it has arguments")
        try expectEqual(held[0].title, "Pay \"x\"\n")
        try expect(!held[1].hasArguments, "null is none")
    }),
    Test("a number is written with the digits sent: no exponent, no trailing zeros, never rounded through Double") {
        try expectEqual(HeldArguments.plain("1.5e-05"), "0.000015")
        try expectEqual(HeldArguments.plain("-2.5E-3"), "-0.0025")
        try expectEqual(HeldArguments.plain("1e+20"), "100000000000000000000")
        try expectEqual(HeldArguments.plain("12.75"), "12.75")
        try expectEqual(HeldArguments.plain("-0.0"), "0")
        // Case 7: past 100 digits written out, shown as sent, and at once, however large the exponent.
        try expectEqual(HeldArguments.plain("1e400"), "1e400")
        try expectEqual(HeldArguments.plain("1e-400"), "1e-400")
        try expectEqual(HeldArguments.plain("1e99"), "1" + String(repeating: "0", count: 99))
        try expectEqual(HeldArguments.plain("1e100"), "1e100")
        try expectEqual(HeldArguments.plain("1e-99"), "0." + String(repeating: "0", count: 98) + "1")
        try expectEqual(HeldArguments.plain("1e-100"), "1e-100")
        try expectEqual(HeldArguments.plain("-1E+400"), "-1E+400")
        try expectEqual(HeldArguments.plain("1234567890e91"), "1234567890e91")
        try expectEqual(HeldArguments.plain("1234567890e90"), "123456789" + String(repeating: "0", count: 91))
        // The count is of the significant digits: trailing zeros sent don't push a number past the bound.
        try expectEqual(HeldArguments.plain("1.0000000000e-95"), "0." + String(repeating: "0", count: 94) + "1")
        try expectEqual(HeldArguments.plain("0.000"), "0")
        // A zero is 0 before its exponent is read, however far it reaches.
        try expectEqual(HeldArguments.plain("0e500"), "0")
        try expectEqual(HeldArguments.plain("-0.00e99999999999999999999"), "0")
        try expectEqual(HeldArguments.plain("1e999999999"), "1e999999999")
        try expectEqual(HeldArguments.plain("-1e-9223372036854775808"), "-1e-9223372036854775808")
        try expectEqual(HeldArguments.plain("1e99999999999999999999"), "1e99999999999999999999")
        let sent = Data(#"{"price": 1.50, "rate": 2.0, "tiny": 1.5e-05, "id_like": 12345678901234567.89, "long": 0.12345678901234567890, "big": 98765432109876543210987}"#.utf8)
        guard case .object(let arguments)? = HeldArguments.parse(sent) else { throw Failure(description: "it doesn't read") }
        try expectEqual(HeldArguments.lines(arguments), [
            "big: 98765432109876543210987", "id_like: 12345678901234567.89", "long: 0.1234567890123456789",
            "price: 1.5", "rate: 2", "tiny: 0.000015",
        ])
    },
    Test("what isn't JSON reads as nothing, and a text keeps its escapes as characters") {
        try expect(HeldArguments.parse(Data("{\"a\": 01}".utf8)) == nil, "a leading zero")
        try expect(HeldArguments.parse(Data("{\"a\": 1} x".utf8)) == nil, "something after")
        try expect(HeldArguments.parse(Data("[1,]".utf8)) == nil, "a trailing comma")
        // A key sent twice: the last one is what runs (Go's decoding in KIFF and planque), so it's the one shown.
        guard case .object(let twice)? = HeldArguments.parse(Data(#"{"to":"a@test","to":"b@test"}"#.utf8)) else { throw Failure(description: "it doesn't read") }
        try expectEqual(HeldArguments.lines(twice), ["to: b@test"])
        guard case .object(let o)? = HeldArguments.parse(Data(#"{"a":"x\ny \u00e9 \ud83d\ude00 \u202e"}"#.utf8)) else { throw Failure(description: "it doesn't read") }
        try expectEqual(HeldArguments.lines(o), ["a: x y é 😀 "])
    },
    Test("a held call says which tool even under a vendor's label, as the iPad's KIFFMapping.says") {
        try expectEqual(CallNames.says("bxkwf7vi_refund_payment", title: "Write Stripe API data"), "Write Stripe API data · refund payment")
        try expectEqual(CallNames.says("bxkwf7vi_refund_payment", title: "Refund a payment"), "Refund a payment")
        try expectEqual(CallNames.says("create_refund", title: "Create refund"), "Create refund")
        try expectEqual(CallNames.says("create_refund", title: "Refund a payment"), "Refund a payment")
        try expectEqual(CallNames.says("bxkwf7vi_refund_payment", title: nil), "refund payment")
        // The vendor's own word in both isn't the action.
        try expectEqual(CallNames.says("stripe_create_refund", title: "Write Stripe API data"), "Write Stripe API data · stripe create refund")
        // planque's four letters of the grant at the end are never shown under a title.
        try expectEqual(CallNames.says("create_refund_repg", title: "Write Stripe API data"), "Write Stripe API data · create refund")
    },
    Test("a tool's name in words is past a server's prefix and the grant's own, as the iPad's toolWords") {
        try expectEqual(CallNames.toolWords("bxkwf7vi_list_accounts"), "list accounts")
        try expectEqual(CallNames.toolWords("bxkwf7vi_refund_payment"), "refund payment")
        // A word is not a prefix.
        try expectEqual(CallNames.toolWords("create_refund"), "create refund")
        try expectEqual(CallNames.toolWords("stripe.create_refund"), "create refund")
        try expectEqual(CallNames.toolWords("kiff__issue-credit"), "issue credit")
        // planque's browser tools never show their grant's mark ("browse open wyyq" was shown).
        try expectEqual(CallNames.toolWords("browse_open_wyyq"), "browse open")
        try expectEqual(CallNames.toolWords("browse_checkout_a1b2"), "browse checkout")
        try expectEqual(CallNames.toolWords("browse_read"), "browse read")
        try expectEqual(CallNames.toolWords("browse_hand_result_k3m9"), "browse hand result")
        try expectEqual(CallNames.toolWords("browse_hand_result"), "browse hand result")
        try expectEqual(CallNames.toolWords("browse_other_data"), "browse other data")
        // Any other tool's last word of four stays.
        try expectEqual(CallNames.toolWords("get_data"), "get data")
        try expectEqual(CallNames.toolWords("send_mail_data"), "send mail data")
    },
    Test("a vendor as people say it carries no direction character, and a control character is a space, as the iPad's vendorWords") {
        try expectEqual(CallNames.vendorWords("mcp.stripe.com"), "Stripe")
        try expectEqual(CallNames.vendorWords("google-calendar-mcp"), "Google calendar")
        try expectEqual(CallNames.vendorWords("ev\u{202E}il\u{2066}co"), "Evilco")
        try expectEqual(CallNames.vendorWords("acme\u{0007}pay"), "Acme pay")
        try expectEqual(CallNames.vendorWords("\u{200F}"), "")
    },
    Test("a call without arguments is named with what it's on, a gateway call without it, as the iPad's held mapping", awaiting: {
        struct Held: Decodable { let exceptions: [HeldCall] }
        let json = #"{"exceptions":[{"id":"e1","subject":"a","action":"stripe.create_refund","title":"Refund a payment","entity_id":"ch_42","created_at":"2026-11-15T00:17:00Z"},{"id":"e2","subject":"a","action":"stripe.create_refund","title":"Refund a payment","entity_id":"call_9","arguments":{"amount":"40"},"created_at":"2026-11-15T00:17:00Z"},{"id":"e3","subject":"a","action":"stripe.create_refund","entity_id":"ch_7","arguments":null,"created_at":"2026-11-15T00:17:00Z"},{"id":"e4","subject":"a","action":"pay.send","created_at":"2026-11-15T00:17:00Z"}]}"#
        let calls = try AccountClient.decoder.decode(Held.self, from: Data(json.utf8)).exceptions
        try expectEqual(calls.map(\.summary), ["Refund a payment ch_42", "Refund a payment", "create refund ch_7", "send"])
    }),
    Test("a held call's amount is the first parameter KIFF names a unit for, and none without one") {
        func call(_ fields: String) throws -> HeldCall {
            try AccountClient.decoder.decode(HeldCall.self, from: Data(#"{"id":"e","subject":"a","action":"refund","created_at":"2026-11-14T18:00:00Z"\#(fields)}"#.utf8))
        }
        let named = try call(#","parameters":{"Amount":64000,"count":3},"parameter_units":{"amount":{"unit":"EUR","scale":2}}"#)
        try expectEqual(named.amount, TafCard.Amount(minor: 64000, unit: "EUR", scale: 2))
        try expectEqual(named.amount?.written(language: "en"), "€640")
        // A number KIFF names no unit for is never shown as money.
        try expectEqual(try call(#","parameters":{"count":3}"#).amount, nil)
        try expectEqual(try call("").amount, nil)
        try expectEqual(try call(#","parameters":"x","parameter_units":7"#).amount, nil)
    },
    Test("a held call is read with KIFF's words as sent, and words that aren't text are left out", awaiting: {
        let (account, transport) = client([(200, held)])
        let all = try await account.heldCalls()
        try expectEqual(transport.sent[0].path, "/v1/me/card-exceptions?status=held")
        try expectEqual(all.map(\.id), ["exc_1", "exc_2"])
        try expectEqual(all[0].title, "Refund a payment")
        try expectEqual(all[0].reasonText, "€640 is over its €500 limit.")
        try expectEqual(all[0].tafAbout, "Dispute #4825")
        try expectEqual(all[0].tafReason, nil)
        try expectEqual(all[0].nextSteps, ["return first"])
        try expectEqual(all[0].canApproveOnce, false)
        try expectEqual(all[0].accountingVersion, 3)
        try expectEqual(all[1].title, nil)
        try expectEqual(all[1].canApproveOnce, true)
        try expectEqual(all[1].accountingVersion, nil)
    }),
    Test("a hold without its id or its time is left out and counted, never the list; a body that isn't KIFF's list is unreadable", awaiting: {
        let (account, _) = client([])
        for body in [#"{"exceptions":[{"subject":"a","action":"b","created_at":"2026-11-14T18:00:00Z"}]}"#,
                     #"{"exceptions":[{"id":"x","subject":"a","action":"b","created_at":"yesterday"}]}"#] {
            let read = try account.heldRead(Data(body.utf8))
            try expectEqual(read.calls.count, 0)
            try expectEqual(read.unread, 1)
        }
        do { _ = try await client([(200, "{}")]).0.heldCalls(); throw Failure(description: "{} was read") } catch let error as KIFFError {
            try expectEqual(error, .unreadable)
        }
    }),
    Test("the answer's message is one field per line, with empty lines for no next step and no note") {
        let message = KIFFMessage.answer(tenant: "t1", callID: "exc_1", answer: .reject, nextStep: nil, accountingVersion: 3, signedAt: "2026-11-14T18:00:00Z")
        try expectEqual(message, "kiff.answer.v1\nt1\nexc_1\nreject\n\n\n3\n2026-11-14T18:00:00Z")
        let full = KIFFMessage.answer(tenant: "t1", callID: "exc_1", answer: .approveOnce, nextStep: "return first", noteHash: "ab", accountingVersion: 3, signedAt: "T")
        try expectEqual(full, "kiff.answer.v1\nt1\nexc_1\napprove-once\nreturn first\nab\n3\nT")
    },
    Test("only a refusal grants nothing, and a Mac with no approval key sends approvals to the phone or a passkey") {
        try expectEqual([Answer.approveOnce, .reject, .changeCard].map(\.grants), [true, false, true])
        try expectEqual(ApprovalRoute.of(.passkey), .phoneOrPasskey)
        try expectEqual(ApprovalRoute.of(.key(Data([1]))), .touchID)
    },
    Test("a refusal is signed over the hold as the person saw it, and sent to that hold", awaiting: {
        var signed = ""
        let (account, transport) = client([(200, "{}")], signMessage: { signed = $0; return "SIG" })
        let call = try await calls()[0]
        try await account.refuse(call, nextStep: "return first", at: Date(timeIntervalSince1970: 1_794_679_200))
        try expectEqual(signed, "kiff.answer.v1\nt1\nexc_1\nreject\nreturn first\n\n3\n2026-11-14T18:00:00Z")
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "POST /v1/me/card-exceptions/exc_1/reject")
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self),
                        #"{"next_step":"return first","signature":{"signed_at":"2026-11-14T18:00:00Z","value":"SIG"}}"#)
    }),
    Test("a refusal is not sent without a key, without the hold's version, or with a next step that isn't the hold's", awaiting: {
        let all = try await calls()
        let (keyless, a) = client([(200, "{}")], signMessage: nil)
        try await refusal(try await keyless.refuse(all[0]), is: "no_device_key")
        let (account, b) = client([(200, "{}")])
        try await refusal(try await account.refuse(all[1]), is: "no_accounting_version")
        try await refusal(try await account.refuse(all[0], nextStep: "pay anyway"), is: "not_a_next_step")
        try expectEqual(a.sent.count + b.sent.count, 0)
    }),
    Test("a refusal asks for the owner just before the key signs, after its own checks, and a refused confirmation signs and sends nothing", awaiting: {
        let all = try await calls()
        var order: [String] = []
        let (account, transport) = client([(200, "{}")], signMessage: { _ in order.append("signed"); return "SIG" })
        try await account.refuse(all[0], confirm: { order.append("confirmed") })
        try expectEqual(order, ["confirmed", "signed"])
        try expectEqual(transport.sent.count, 1)
        // A hold that fails its own checks never asks.
        var asked = false
        try await refusal(try await account.refuse(all[1], confirm: { asked = true }), is: "no_accounting_version")
        try expectEqual(asked, false)
        struct Closed: Error {}
        let (unconfirmed, quiet) = client([(200, "{}")], signMessage: { _ in throw Failure(description: "signed") })
        do {
            try await unconfirmed.refuse(all[0], confirm: { throw Closed() })
            throw Failure(description: "sent")
        } catch let error as Unconfirmed {
            try expect(error.error is Closed, "the prompt's own error")
        }
        try expectEqual(quiet.sent.count, 0)
    }),
    Test("a call is announced once, never those already waiting, and again if it is held again", awaiting: {
        let all = try await calls()
        var announced = Announced()
        try expectEqual(announced.new(in: [all[0]]).map(\.id), [])
        try expectEqual(announced.new(in: all).map(\.id), ["exc_2"])
        try expectEqual(announced.new(in: all).map(\.id), [])
        try expectEqual(announced.new(in: [all[0]]).map(\.id), [])
        try expectEqual(announced.new(in: all).map(\.id), ["exc_2"])
    }),
    Test("a notification says the app's line, then KIFF's words for the call", awaiting: {
        let all = try await calls()
        let words = try Words(language: "fr", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let first = Announcement(all[0], words: words)
        try expectEqual(first.title, words("alert.needs_you"))
        try expectEqual(first.body, "Refund a payment · €640 is over its €500 limit.")
        // No title and none of KIFF's words: the reason is still said, as every app says it ("Outside the Card").
        try expectEqual(Announcement(all[1], words: words).body, words("card.outcome.outside"))
        try expectEqual(first.id, "exc_1")
    }),
    Test("an Arabic notification's lines start with one U+200F as shown; KIFF's marks are taken out; French ones get none", awaiting: {
        let all = try await calls()
        let folder = URL(fileURLWithPath: ".shared/app/strings")
        let arabic = Announcement(all[0], words: try Words(language: "ar", folder: folder))
        // The title is the app's Arabic line ("taf بانتظارك" starts with a Latin word), marked once as shown.
        try expectEqual(arabic.shownTitle, "\u{200F}" + Words.withoutDirection(arabic.title))
        try expect(!arabic.title.hasPrefix("\u{200F}"), "the line itself stays unmarked")
        // KIFF's words in an Arabic alert: no mark of their own survives, and a line with no Arabic letter gets none.
        try expect(!arabic.shownBody.unicodeScalars.contains { $0.value == 0x202E || $0.value == 0x2069 }, "no control of KIFF's")
        let french = Announcement(all[0], words: try Words(language: "fr", folder: folder))
        try expectEqual(french.shownTitle, french.title)
        try expectEqual(french.shownBody, french.body)
    }),
    Test("KIFF's refusal of an answer reaches the person as its code", awaiting: {
        let (account, _) = client([(409, #"{"error":"already_answered"}"#)])
        let call = try await calls()[0]
        do { try await account.refuse(call); throw Failure(description: "taken") } catch let error as KIFFError {
            try expectEqual(error, .refused(status: 409, code: "already_answered"))
        }
    }),
    Test("Did this happen? is KIFF's list as the iPad reads it: a call needs its proposal, the rest defaults", awaiting: {
        let list = #"{"calls":[{"proposal":"p1","title":"Refund a payment","status":"unknown","amount":4000,"unit":"EUR","words":"Refund a payment: 40.00 EUR.","status_words":"Its answer was lost."},{"proposal":"p2","amount":725}]}"#
        let (account, transport) = client([(200, list), (200, "{}"), (200, #"{"calls":[{"title":"no proposal"}]}"#), (200, #"{"calls":[{"proposal":"p3","amount":"40"}]}"#)])
        let calls = try await account.didThisHappen()
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/me/did-this-happen")
        try expectEqual(calls.map(\.proposal), ["p1", "p2"])
        try expectEqual(calls[0].statusWords, "Its answer was lost.")
        try expectEqual(calls[1].title, "")
        try expectEqual(calls[1].status, "unknown")
        // No unit is no places, as the iPad's `Money.init`; a unit without a scale is two.
        try expectEqual(calls[1].money, TafCard.Amount(minor: 725, unit: nil, scale: 0))
        try expectEqual(calls[0].money, TafCard.Amount(minor: 4000, unit: "EUR", scale: 2))
        let empty = try await account.didThisHappen()
        try expectEqual(empty, [])
        let noProposal = try? await account.didThisHappen()
        try expect(noProposal == nil, "a call without its proposal doesn't read")
        let wrongType = try? await account.didThisHappen()
        try expect(wrongType == nil, "an amount that isn't a number doesn't read")
    }),
    Test("Did this happen?'s answer is the iPad's request, the security key's act: POST to its proposal, happened true or false") {
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let yes = KeyAct.happened(proposal: "p/1", true), no = KeyAct.happened(proposal: "p/1", false)
        try expectEqual(yes.method + " " + yes.path, "POST /v1/me/did-this-happen/p%2F1")
        try expectEqual(no.path, yes.path)
        try expectEqual(String(decoding: yes.body, as: UTF8.self), #"{"happened":true}"#)
        try expectEqual(String(decoding: no.body, as: UTF8.self), #"{"happened":false}"#)
        try expectEqual(yes.title(words, device: "Refund a payment"), "Say it happened: Refund a payment")
        try expectEqual(no.title(words, device: "Refund a payment"), "Say it didn't happen: Refund a payment")
    },
    Test("who answers held calls is KIFF's holds.answer; a KIFF that doesn't say leaves it to KIFF") {
        let me = { (json: String) in try AccountClient.decoder.decode(Me.self, from: Data(json.utf8)) }
        try expectEqual(try me(#"{"capabilities":["holds.answer"]}"#).answersHolds, true)
        try expectEqual(try me(#"{"capabilities":["taf.use"]}"#).answersHolds, false)
        try expectEqual(try me("{}").answersHolds, true)
    },
    Test("a step is read as the iPad reads it: its hand-off is needed, the rest has defaults, and Home's steps are strict") {
        let step = try JSONDecoder().decode(YourStep.self, from: Data(#"{"handoff":"h1","taf":{"id":"t1","name":"Refunds"},"what":"Approve the transfer in Qonto","why":7,"words":{"title":"Your step","done":"Done","skip":"Skip it"}}"#.utf8))
        try expectEqual(step.handoff, "h1")
        try expectEqual(step.taf?.name, "Refunds")
        try expectEqual(step.why, "")
        try expectEqual(step.words.done, "Done")
        try expect((try? JSONDecoder().decode(YourStep.self, from: Data(#"{"what":"no hand-off"}"#.utf8))) == nil, "no hand-off doesn't read")
        let page = { (steps: String) in try AccountClient.decoder.decode(Home.Page.self, from: Data(("{\"tafs\":[],\"your_steps\":" + steps + "}").utf8)) }
        try expectEqual(try page(#"[{"handoff":"h1"},{"handoff":"h2"}]"#).yourSteps.map(\.handoff), ["h1", "h2"])
        try expect((try? page(#"[{"handoff":"h1"},{"what":"x"}]"#)) == nil, "a step that doesn't read makes Home unreadable, as on the iPad")
        try expectEqual(try AccountClient.decoder.decode(Home.Page.self, from: Data(#"{"tafs":[]}"#.utf8)).yourSteps, [])
    },
    Test("a step's link is a button only as tafs cloud vouched for it: https, its host apart and its own, and the button's words") {
        func link(_ json: String) throws -> String? {
            try JSONDecoder().decode(YourStep.self, from: Data(json.utf8)).openLink.map { "\($0.url.absoluteString) \($0.host) \($0.words)" }
        }
        try expectEqual(try link(#"{"handoff":"h","link":"https://app.qonto.com/t/1","link_host":"app.qonto.com","words":{"open":"Open Qonto"}}"#), "https://app.qonto.com/t/1 app.qonto.com Open Qonto")
        try expectEqual(try link(#"{"handoff":"h","link":"http://app.qonto.com/t/1","link_host":"app.qonto.com","words":{"open":"Open Qonto"}}"#), nil)
        try expectEqual(try link(#"{"handoff":"h","link":"https://evil.example/t/1","link_host":"app.qonto.com","words":{"open":"Open Qonto"}}"#), nil)
        try expectEqual(try link(#"{"handoff":"h","link":"https://app.qonto.com/t/1","link_host":"app.qonto.com"}"#), nil)
    },
    Test("a step's refusal keeps KIFF's error and reason, and the app's own line is by its status", awaiting: {
        let (account, transport) = client([(403, #"{"error":"forbidden","reason":"role_forbidden"}"#), (409, "<html>")])
        do { _ = try await account.handoff("h/1"); throw Failure(description: "read") } catch let refusal as StepRefusal {
            try expectEqual(refusal, StepRefusal(status: 403, body: Data(#"{"error":"forbidden","reason":"role_forbidden"}"#.utf8)))
            try expectEqual(refusal.reason, "role_forbidden")
        }
        try expectEqual(transport.sent[0].path, "/v1/me/handoffs/h%2F1")
        do { try await account.answerHandoff("h1", answer: "done", signedAt: "T", signature: "SIG"); throw Failure(description: "sent") } catch let refusal as StepRefusal {
            try expectEqual(refusal.status, 409)
            try expectEqual(refusal.error, nil)
        }
        let keys = [0, 401, 403, 409, 429, 503, 418].map(StepRefusal.plainKey)
        try expectEqual(keys, ["error.offline", "error.youre_signed_out", "error.not_allowed", "error.changed", "error.busy", "error.down", "error.ours"])
        // KIFF's vector, byte for byte (its signature is checked on a Mac).
        try expectEqual(KIFFMessage.handoff(tenant: "t_vector", handoffID: "ho_0123456789abcdef01234567", answer: "done", signedAt: "2026-11-11T17:00:00Z"),
                        "kiff.handoff.v1\nt_vector\nho_0123456789abcdef01234567\ndone\n1\n2026-11-11T17:00:00Z")
    }),
    Test("a step's answer signs kiff.handoff.v1 line by line, at a time never the same twice") {
        try expectEqual(KIFFMessage.handoff(tenant: "t1", handoffID: "h1", answer: "done", version: 2, signedAt: "2026-11-15T12:00:00.000Z"),
                        "kiff.handoff.v1\nt1\nh1\ndone\n2\n2026-11-15T12:00:00.000Z")
        let now = Date(timeIntervalSince1970: 1_894_000_000)
        let first = SigningTime.next(now: now), second = SigningTime.next(now: now)
        try expect(first != second, "two answers at the same moment sign different times")
        try expect(first.hasSuffix("Z") && first.contains("."), "RFC 3339 with milliseconds: \(first)")
    },
    Test("a step's hand-off is read, then answered with its signature, by its escaped id", awaiting: {
        let (account, transport) = client([(200, #"{"id":"h/1","version":2,"status":"waiting"}"#), (200, "{}"), (200, #"{"id":"h2"}"#)])
        let handoff = try await account.handoff("h/1")
        try expectEqual(handoff.version, 2)
        try await account.answerHandoff("h/1", answer: "skipped", signedAt: "2026-11-15T12:00:00.000Z", signature: "SIG")
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["GET /v1/me/handoffs/h%2F1", "POST /v1/me/handoffs/h%2F1/answer"])
        try expectEqual(String(decoding: transport.sent[1].body, as: UTF8.self), #"{"answer":"skipped","signature":{"signed_at":"2026-11-15T12:00:00.000Z","value":"SIG"}}"#)
        let bare = try await account.handoff("h2")
        try expectEqual(bare.version, 1)
        try expectEqual(bare.status, "")
    }),
    Test("alerts on this Mac are off until the person turns them on, kept per account; sound is on until turned off; no alerts, no sound") {
        let name = "tafs.tests.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: name) else { throw Failure(description: "no defaults") }
        defer { defaults.removePersistentDomain(forName: name) }
        try expectEqual(AlertPrefs(defaults: defaults, account: "t-a"), AlertPrefs(on: false, sound: true))
        AlertPrefs(on: true, sound: false).save(to: defaults, account: "t-a")
        try expectEqual(AlertPrefs(defaults: defaults, account: "t-a"), AlertPrefs(on: true, sound: false))
        // Another account on this Mac doesn't inherit the first one's choice; Sound is the Mac's.
        try expectEqual(AlertPrefs(defaults: defaults, account: "t-b"), AlertPrefs(on: false, sound: false))
        try expectEqual(AlertPrefs(on: false, sound: true).plays, false)
        try expectEqual(AlertPrefs(on: true, sound: true).plays, true)
    },
    Test("a held step that fills a field in Chrome reads as one, whatever the browser block holds (docs/chrome.md)", awaiting: {
        func fills(_ browser: String) async throws -> Bool {
            let json = #"{"exceptions":[{"id":"e","subject":"a","action":"browser.act","created_at":"2026-11-14T18:00:00Z""# + browser + "}]}"
            guard let call = try await client([(200, json)]).0.heldCalls().first else { throw Failure(description: "no call") }
            return call.fillsInChrome
        }
        // Each browser block, and whether it reads as a fill.
        let cases: [(String, Bool)] = [
            ("", false),
            (#","browser":null"#, false),
            (#","browser":{"site":"shop.example","action_words":"Click Place order"}"#, false),
            (#","browser":{"site":"shop.example","fill":null}"#, false),
            (#","browser":{"site":"shop.example","fill":{"field_ref":"f1"}}"#, true),
            (#","browser":{"site":"shop.example","sealed_fill":{"sealed":"h"}}"#, true),
            (#","browser":{"fill":"anything"}"#, true),
            (#","browser":"fill""#, true),
        ]
        var read: [Bool] = []
        for (browser, _) in cases { read.append(try await fills(browser)) }
        try expectEqual(read, cases.map(\.1))
    }),
    Test("every row of the shared held-shown table draws as it says: KIFF's words on one line and on the card, else the outcome, and Approve once only as KIFF allows, as every app") {
        let table = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/held-shown.json"))) as? [String: Any]
        let rows = table?["rows"] as? [[String: Any]] ?? []
        try expect(rows.count >= 13, "the table holds every row")
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        for row in rows {
            let id = row["id"] as? String ?? ""
            let hold = try JSONSerialization.data(withJSONObject: row["hold"] as? [String: Any] ?? [:])
            let call = try AccountClient.decoder.decode(HeldCall.self, from: hold)
            let expect_ = row["expect"] as? [String: Any] ?? [:]
            if let reason = expect_["reason"] as? String {
                try expect(call.reasonLine(words) == reason, "\(id): one line \(call.reasonLine(words) ?? "nil")")
                try expect(HeldRow(call, tafs: []).reason == reason, "\(id): the list row")
            }
            let lines = expect_["reason_lines"] as? String ?? expect_["reason"] as? String
            if let lines { try expect(call.reasonCard(words) == lines, "\(id): the card \(call.reasonCard(words) ?? "nil")") }
            if let outcome = expect_["outcome"] as? String {
                // No words of KIFF's to draw: the outcome's shared words, "Outside the Card" for none.
                try expect(call.reasonText == nil, "\(id): no reason of KIFF's read")
                try expect((call.reasonOutcome ?? "") == outcome, "\(id): outcome \(call.reasonOutcome ?? "")")
                try expect(call.reasonLine(words) == HeldCall.outcomeLine(outcome.isEmpty ? nil : outcome, words), "\(id): drawn in the shared words")
            }
            try expect(call.approvableOnce == (expect_["approve_once"] as? Bool ?? false), "\(id): approve once")
        }
        // Table B's next rows (B1e, B1f), held here too: KIFF's spaces as sent, none folded or trimmed; a CR LF or a lone CR
        // one line break on the card, and each control a space on one line.
        try expectEqual(HeldCall.oneLine("  Over  the day's 20 calls "), "  Over  the day's 20 calls ")
        try expectEqual(HeldCall.asDrawn("  Over  the day's 20 calls "), "  Over  the day's 20 calls ")
        try expectEqual(HeldCall.oneLine("Sends to:\r\nshop A\rshop B"), "Sends to:  shop A shop B")
        try expectEqual(HeldCall.asDrawn("Sends to:\r\nshop A\rshop B"), "Sends to:\nshop A\nshop B")
        // B2g: words made only of U+200B, U+2060 or U+FEFF (with spaces, marks or controls) are no words; inside real words
        // they're drawn as sent. B1g: U+2028 and U+2029 are a break on the card and a space on one line.
        for none in ["\u{200B}", "\u{2060}\u{FEFF}", " \u{200B}\u{200E}\u{0007} ", "\u{00AD}", "\u{180E}\u{200D}", "\u{2064}\u{206A}\u{206F}", "\u{E0001}\u{E007F}"] { try expect(HeldCall.showsNothing(none), "no words: \(none.unicodeScalars.map { String($0.value, radix: 16) })") }
        try expect(!HeldCall.showsNothing("Over\u{200B}the limit"), "a zero-width space inside words")
        // B2i: tafs cloud's other blank characters are no words alone, and stay as sent inside real words.
        for blank in ["\u{3164}", "\u{115F}\u{1160}", " \u{FFA0} ", "\u{2800}", "\u{034F}", "\u{FE0F}", "\u{1D173}\u{1BCA0}"] {
            try expect(HeldCall.showsNothing(blank), "B2i: \(blank.unicodeScalars.map { String($0.value, radix: 16) })")
        }
        try expect(!HeldCall.showsNothing("\u{2764}\u{FE0F}"), "an emoji with its variation selector shows")
        try expectEqual(CallNames.shownText(" \u{2764}\u{FE0F} "), "\u{2764}\u{FE0F}")
        // Beyond the reason: every "no words" check reads words as drawn (`CallNames.shownText`), so invisible-only words are none.
        try expectEqual(CallNames.shownText("\u{200B}\u{FEFF} \u{2060}"), "")
        try expectEqual(CallNames.shownText(" Ana\u{200B}Lopez "), "Ana\u{200B}Lopez")
        try expectEqual(HeldCall.oneLine("Over\u{200B}the limit"), "Over\u{200B}the limit")
        let invisible = try AccountClient.decoder.decode(HeldCall.self, from: Data(#"{"id":"e","subject":"a","action":"refund","created_at":"2026-11-14T18:00:00Z","reason_text":"\u200b\ufeff","breaches":[{"outcome":"limit_reached"}]}"#.utf8))
        try expect(invisible.reasonText == nil && !invisible.approvableOnce, "B2g: no reason, Refuse only")
        try expectEqual(HeldCall.oneLine("Sends to:\u{2028}shop A\u{2029}shop B"), "Sends to: shop A shop B")
        try expectEqual(HeldCall.asDrawn("Sends to:\u{2028}shop A\u{2029}shop B"), "Sends to:\nshop A\nshop B")
    },
]
