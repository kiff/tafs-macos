import Foundation

private func state(_ json: String) throws -> TafVersions.State {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(TafVersions.State.self, from: Data(json.utf8))
}

private let two = #"{"versions":[{"n":1,"live":true,"created":"2026-12-28T10:00:00Z","trials":[]},{"n":2,"live":false,"created":"2026-12-28T11:00:00Z","trials":[]}]"#

/// The ask's own request, as KIFF reads it: method, the service's address and the body, in that order.
private func wire(_ ask: Ask?) -> [String: String] {
    guard let ask, let object = try? JSONSerialization.jsonObject(with: ask.body) as? [String: String] else { return [:] }
    return object
}

let tafVersionAskTests: [Test] = [
    Test("a Mac with no key asks the phone to sign the version's switch itself, with the body the switch sends, so the taf runs on until the yes") {
        let asked = wire(VersionAsk.switchAsk(taf: "taf_7", n: 2))
        try expectEqual(asked["method"], "POST")
        try expectEqual(asked["url"], "https://cloud.tafs.kiff.dev/v1/tafs/taf_7/versions/2/switch")
        try expectEqual(asked["body"], #"{"redraft":false,"stop_blocking":false}"#)
    },

    Test("the Card a switch waits for is asked as KIFF's confirm of that draft at the version shown, and nothing without either") {
        let asked = wire(VersionAsk.cardAsk(draft: "dr_9", version: "v3"))
        try expectEqual(asked["method"], "POST")
        try expect(asked["url"]?.hasPrefix("https://api.kiff.dev/v1/me/agent-drafts/dr_9/confirm") == true, "KIFF's confirm of that draft")
        try expect(VersionAsk.cardAsk(draft: "", version: "v3") == nil, "no draft: nothing asked")
        try expect(VersionAsk.cardAsk(draft: "dr_9", version: "") == nil, "no version shown: nothing asked")
    },

    Test("where a version stands decides what's asked: live, nothing; waiting for its Card, the Card; else its switch") {
        let s = try state(two + "}")
        try expectEqual(VersionAsk.look(versions: s.versions, switching: s.switching, n: 1), .live)
        try expectEqual(VersionAsk.look(versions: s.versions, switching: s.switching, n: 2), .neither)
        let waits = try state(two + #","switching":{"n":2,"draft":"dr_9","at":"2026-12-28T12:00:00Z"}}"#)
        try expectEqual(VersionAsk.look(versions: waits.versions, switching: waits.switching, n: 2), .waitsForCard(draft: "dr_9"))
        // Another version's switch says nothing of this one; a switch with no draft waits for no Card.
        try expectEqual(VersionAsk.look(versions: waits.versions, switching: waits.switching, n: 1), .live)
        let noCard = try state(two + #","switching":{"n":2,"draft":null,"at":"2026-12-28T12:00:00Z"}}"#)
        try expectEqual(VersionAsk.look(versions: noCard.versions, switching: noCard.switching, n: 2), .neither)
    },
]
