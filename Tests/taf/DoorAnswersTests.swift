import Foundation

private let sheet = #"{"title":"Answers any proven address","sections":[{"heading":"What it does","text":"Mail from someone you haven't paired can start Refunds."}]}"#

/// An email door as tafs cloud serves it, with its two answer settings and their words.
func answersDoorJSON(proven: Bool = false, replies: String = "ask", proof: String = "proven", kind: String = "email", words: String? = nil) -> String {
    let w = words ?? #"{"state":"Open","tap":"Tap","settings":"Below","proven_senders":{"title":"Answers any proven address","line":"Mail from someone you haven't paired runs the taf.","on_prompt":"Let this taf answer anyone whose address is proven","sheet":\#(sheet)},"replies":{"title":"Sends its replies by itself","line":"Replies to your paired senders go out.","on_prompt":"Let this taf send its replies by itself"}}"#
    return #"{"id":"door_e","app":"email","kind":"\#(kind)","label":"Email","open":true,"address":"refunds@tafs.example","proof":"\#(proof)","how":"","keys":[],"today":0,"limit":20,"resting":false,"proven_senders":\#(proven),"replies":"\#(replies)","words":\#(w)}"#
}

private func door(_ json: String) throws -> TafDoors.Door { try AccountClient.decoder.decode(TafDoors.Door.self, from: Data(json.utf8)) }

let tafDoorAnswersTests: [Test] = [
    Test("an email door's answer settings and their words are read whole or not at all, and only on a proven email door") {
        let d = try door(answersDoorJSON(proven: true, replies: "auto"))
        try expect(d.hasAnswerSettings)
        try expectEqual(d.provenSenders, true)
        try expectEqual(d.replies, "auto")
        try expectEqual(d.words?.provenSenders?.whole, true)
        try expectEqual(d.words?.provenSenders?.sheet?.title, "Answers any proven address")
        let half = try door(answersDoorJSON(words: #"{"state":"Open","tap":"Tap","settings":"Below","proven_senders":{"title":"x","line":"y"},"replies":"nope"}"#))
        try expectEqual(half.words?.provenSenders?.whole, false)
        try expectEqual(half.words?.replies?.whole, false)
        try expect(!(try door(answersDoorJSON(proof: "none")).hasAnswerSettings))
        try expect(!(try door(answersDoorJSON(kind: "slack")).hasAnswerSettings))
    },
    Test("the body is only what changes, in Android's order, and only turning on widens") {
        try expectEqual(String(decoding: TafDoors.Door.answersBody(provenSenders: true), as: UTF8.self), #"{"proven_senders":true}"#)
        try expectEqual(String(decoding: TafDoors.Door.answersBody(replies: "auto"), as: UTF8.self), #"{"replies":"auto"}"#)
        try expectEqual(String(decoding: TafDoors.Door.answersBody(replies: "x", provenSenders: false), as: UTF8.self), #"{"replies":"ask","proven_senders":false}"#)
        try expect(TafDoors.Door.answersWiden(replies: nil, provenSenders: true) && TafDoors.Door.answersWiden(replies: "auto", provenSenders: nil))
        try expect(!TafDoors.Door.answersWiden(replies: "ask", provenSenders: false))
    },
    Test("turning one on is the key's PATCH of exactly those bytes, under tafs cloud's prompt") {
        let act = KeyAct.doorAnswers(taf: "taf 1", door: "door/e", body: TafDoors.Door.answersBody(provenSenders: true))
        try expectEqual(act.method, "PATCH")
        try expectEqual(act.path, "/v1/tafs/taf%201/doors/door%2Fe")
        try expectEqual(String(decoding: act.body, as: UTF8.self), #"{"proven_senders":true}"#)
        try expectEqual(act.title(Words(language: "en", lines: [:]), device: "Let this taf answer anyone whose address is proven"), "Let this taf answer anyone whose address is proven")
    },
]
