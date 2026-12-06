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

let tafDoorCasesTests: [Test] = [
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
    Test("one case reads bare, and the list reads whole: a case that doesn't read fails it, never vanishes") {
        let bare = #"{"id":"c1","door":"email","from":"a@b.example","status":"handled","at":"2026-10-24T09:00:00.000Z","messages":[],"actions":[]}"#
        try expectEqual(try AccountClient.decoder.decode(DoorCase.self, from: Data(bare.utf8)).id, "c1")
        try expect((try? AccountClient.decoder.decode(DoorCaseList.self, from: Data(#"{"cases":[\#(bare),{"id":"bad"}]}"#.utf8))) == nil, "one unreadable case fails the list")
        try expectEqual(try AccountClient.decoder.decode(DoorCaseList.self, from: Data(#"{"cases":[]}"#.utf8)).cases, [])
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
]
