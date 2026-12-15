import Foundation

/// A held call as KIFF lists one, with `extra` fields added.
private func heldCall(_ id: String = "ce_9", extra: String = "") throws -> HeldCall {
    let json = #"{"id":""# + id + #"","subject":"support-1","action":"send_reply","title":"Send a reply","created_at":"2026-12-15T15:02:00Z","accounting_version":3"# + extra + "}"
    return try AccountClient.decoder.decode(HeldCall.self, from: Data(json.utf8))
}

private let at = Date(timeIntervalSince1970: 1_797_346_800) // 2026-12-15T15:00:00Z

private func asked(_ status: String, ends: String = "2026-12-15T15:04:12Z") -> Asked {
    Asked(id: "ask_1", status: AskStatus(status), expiresAt: ends, phoneName: "Sam's iPhone")
}

let approvalsHeldAskTests: [Test] = [
    Test("a Mac that asks its phone offers Approve once by asking, only where the phone can approve the call whole") {
        let call = try heldCall()
        try expect(HeldAsk.offers(call, mayAsk: true), "a held call, on a phone session")
        try expect(!HeldAsk.offers(call, mayAsk: false), "a session that may not ask")
        try expect(!HeldAsk.offers(try heldCall(extra: #","can_approve_once":false"#), mayAsk: true), "over a total")
        // An id the phone wouldn't read names no hold, so nothing is asked.
        try expect(!HeldAsk.offers(try heldCall("a b"), mayAsk: true), "an id with a space")
    },
    Test("the wait (M2) counts down to the ask's end, and reads as no answer once it's past, never as done") {
        try expectEqual(HeldAsk.shown(asked("open"), now: at), .waiting(left: "4:12"))
        try expectEqual(HeldAsk.shown(asked("open", ends: "2026-12-15T15:00:00.5Z"), now: at), .waiting(left: "0:00"))
        try expectEqual(HeldAsk.shown(asked("open", ends: "2026-12-15T16:04:12+01:00"), now: at), .waiting(left: "4:12"))
        try expectEqual(HeldAsk.shown(asked("open", ends: "2026-12-15T15:00:00Z"), now: at), .noAnswer)
        // A word this app doesn't know waits as open does: shown as waiting, never as approved.
        try expectEqual(HeldAsk.shown(asked("signing"), now: at), .waiting(left: "4:12"))
        try expectEqual(HeldAsk.shown(asked("signing", ends: "2026-12-15T14:59:00Z"), now: at), .noAnswer)
    },
    Test("the outcomes (M3), as the words' table: approved, declined, no answer, cancelled, no phone, not taken; paused has no Ask again") {
        try expectEqual(HeldAsk.shown(asked("done"), now: at), .approved)
        try expectEqual(HeldAsk.shown(asked("declined"), now: at), .declined)
        try expectEqual(HeldAsk.shown(asked("expired"), now: at), .noAnswer)
        // A device removed, or no phone for this computer: the in-force "can't approve here", with no Ask again.
        try expectEqual(HeldAsk.shown(asked("ended"), now: at), .noPhone)
        try expectEqual(HeldAsk.shown(.noPhoneToAsk), .noPhone)
        try expectEqual(HeldAsk.shown(.viewOnly), .noPhone)
        try expect(!HeldAsk.asksAgain(.noPhone), "no phone, no Ask again")
        try expectEqual(HeldAsk.line(.noPhone, device: "P")?.key, "approval.device_can_not_approve_approve")
        // This Mac's own Cancel: the reply stays held, with no line, and Send asks again.
        try expectEqual(HeldAsk.shown(asked("cancelled"), now: at), .cancelled)
        try expect(HeldAsk.line(.cancelled, device: "P") == nil && HeldAsk.asksAgain(.cancelled), "cancelled")
        try expectEqual(HeldAsk.shown(.paused), .paused)
        for refused in [AskRefused.askOpen, .notAskable, .unavailable, .other] {
            try expectEqual(HeldAsk.shown(refused), .notTaken)
        }
        try expectEqual([HeldAsk.Shown.declined, .noAnswer, .notTaken].map(HeldAsk.asksAgain), [true, true, true])
        try expectEqual([HeldAsk.Shown.waiting(left: "1:00"), .approved, .paused].map(HeldAsk.asksAgain), [false, false, false])
    },
    Test("each frame's line is its words' key, with the phone's name or the time left") {
        try expectEqual(HeldAsk.line(.waiting(left: "4:12"), device: "Sam's iPhone")?.key, "approval.ask_wait_left")
        try expectEqual(HeldAsk.line(.waiting(left: "4:12"), device: "Sam's iPhone")?.values, ["time": "4:12"])
        try expectEqual(HeldAsk.line(.approved, device: "Sam's iPhone")?.key, "approval.ask_approved_on")
        try expectEqual(HeldAsk.line(.declined, device: "Sam's iPhone")?.values, ["device": "Sam's iPhone"])
        try expectEqual(HeldAsk.line(.noAnswer, device: "P")?.key, "approval.ask_no_answer")
        try expectEqual(HeldAsk.line(.paused, device: "P")?.key, "approval.ask_paused")
        try expectEqual(HeldAsk.line(.notTaken, device: "P")?.key, "common.didnt_go_through")
        // Paused with no phone named: never a blank name in the line.
        try expectEqual(HeldAsk.line(.paused, device: "")?.key, "common.didnt_go_through")
        try expectEqual(HeldAsk.left(until: at.addingTimeInterval(3599), at: at), "59:59")
        try expectEqual(HeldAsk.left(until: at.addingTimeInterval(-5), at: at), "0:00")
    },
    Test("KIFF's answer names the phone it woke: phone_name, cleaned and capped; none, or blank, is no name") {
        let read = Asked.read(Data(#"{"id":"ask_1","status":"open","expires_at":"2026-12-15T15:05:00Z","phone_name":"Sam\u202e's\u0007 iPhone"}"#.utf8))
        try expectEqual(read?.phoneName, "Sam's  iPhone")
        let long = Asked.read(Data((#"{"id":"ask_1","status":"open","expires_at":"2026-12-15T15:05:00Z","phone_name":""# + String(repeating: "a", count: 100) + #""}"#).utf8))
        try expectEqual(long?.phoneName?.count, 64)
        for body in [#"{"id":"ask_1","status":"open","expires_at":"2026-12-15T15:05:00Z"}"#,
                     #"{"id":"ask_1","status":"open","expires_at":"2026-12-15T15:05:00Z","phone_name":" \u200f "}"#] {
            try expect(Asked.read(Data(body.utf8))?.phoneName == nil, body)
        }
        try expectEqual(AskStatus("cancelled"), .cancelled)
        try expect(AskStatus.cancelled.isOver, "a cancelled ask is over")
        try expectEqual(AskRefused(status: 403, body: Data(#"{"error":"no_phone_to_ask"}"#.utf8)), .noPhoneToAsk)
    },
    Test("Cancel is this Mac's signed POST to the ask's cancel route, with no body; KIFF's view after it must be the same ask", awaiting: {
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_mac", approvalMode: "phone")
        let open = Asked(id: "ask_1", status: .open, expiresAt: "2026-12-15T15:05:00Z", phoneName: nil)
        let transport = CannedTransport([(200, #"{"id":"ask_1","status":"cancelled","expires_at":"2026-12-15T15:05:00Z"}"#)])
        var signed: Data?
        let answer = try await AsksClient(transport: transport, session: session).cancel(open) { signed = $0; return "t=x,v1=sig" }
        try expectEqual(answer, .now(Asked(id: "ask_1", status: .cancelled, expiresAt: "2026-12-15T15:05:00Z", phoneName: nil)))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/asks/ask_1/cancel"])
        try expectEqual(transport.sent[0].body, Data())
        try expectEqual(signed, Data())
        try expectEqual(transport.sent[0].headers["KIFF-Device-Signature"], "t=x,v1=sig")
        // Another ask's view, or KIFF's refusal (another device's 404, a 409 for an ask no longer open): not cancelled.
        for (status, body) in [(200, #"{"id":"ask_2","status":"cancelled","expires_at":"2026-12-15T15:05:00Z"}"#),
                               (404, #"{"error":"not_found"}"#), (409, #"{"error":"ask_not_open"}"#)] {
            let other = try await AsksClient(transport: CannedTransport([(status, body)]), session: session).cancel(open) { _ in "h" }
            try expectEqual(other, .unexpected)
        }
    }),
]
