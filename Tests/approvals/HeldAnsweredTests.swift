import Foundation

private func call(_ id: String, _ subject: String) throws -> HeldCall {
    let json = #"{"id":""# + id + #"","subject":""# + subject + #"","action":"send_reply","title":"Send a reply","created_at":"2026-12-28T04:00:00Z","accounting_version":3,"reason_text":"It waits for you."}"#
    return try AccountClient.decoder.decode(HeldCall.self, from: Data(json.utf8))
}

let approvalsHeldAnsweredTests: [Test] = [
    Test("a taf's open chat hears that one of its held calls was answered elsewhere, and only its own") {
        let calls = [try call("ce_1", "desk-1"), try call("ce_2", "desk-1"), try call("ce_3", "other-1")]
        let before = HeldAnswered.held(calls, agent: "desk-1")
        try expect(before == ["ce_1", "ce_2"], "only this taf's agent's calls")
        // The phone said yes to ce_1 eleven minutes later: Needs you no longer lists it.
        let after = HeldAnswered.held([calls[1], calls[2]], agent: "desk-1")
        try expect(HeldAnswered.answered(before: before, now: after), "one of its own is gone")
        // Another taf's call answered says nothing to this chat; a new one held says nothing either.
        try expect(!HeldAnswered.answered(before: before, now: HeldAnswered.held([calls[0], calls[1]], agent: "desk-1")), "the other taf's")
        try expect(!HeldAnswered.answered(before: before, now: before.union(["ce_4"])), "a new one held")
        try expect(!HeldAnswered.answered(before: [], now: []), "none held, none answered")
    },
]
