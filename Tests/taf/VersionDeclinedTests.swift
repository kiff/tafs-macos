import Foundation

private let words = try! Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))

/// A version its person declined takes no yes on any app, and says so in tafs cloud's word, on its page and on Coach's card
/// (`.shared/contracts/taf-versions-declined.json`, written by tafs cloud's tests).
private func declinedVersions() throws -> [TafVersions.Version] {
    let root = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/taf-versions-declined.json"))) as? [String: Any]
    let answer = try JSONSerialization.data(withJSONObject: root?["answer"] ?? [:])
    return try AccountClient.decoder.decode(TafVersions.State.self, from: answer).versions
}

let tafVersionDeclinedTests: [Test] = [
    Test("a version's note is drawn as KIFF's lines, and marks alone are no note") {
        func note(_ said: String) throws -> String? {
            let json = #"{"versions":[{"n":2,"created":"2026-10-20T09:00:00Z","live":false,"note":"# + said + "}]}"
            return try AccountClient.decoder.decode(TafVersions.State.self, from: Data(json.utf8)).versions[0].note
        }
        try expectEqual(try note(#""\u200b\u202e""#), nil)
        try expectEqual(try note(#""  ""#), nil)
        try expectEqual(try note(#""Refunds\u202e up to 30""#), "Refunds up to 30")
        try expectEqual(try note(#""Line one\r\nLine two""#), "Line one\nLine two")
        try expectEqual(try note("null"), nil)
    },
    Test("a version its person declined says tafs cloud's word in place of the Card it would bring; the others as before") {
        let versions = try declinedVersions()
        try expectEqual(versions.map(\.declined), [false, true])
        try expectEqual(versions[1].declinedWords, "Declined")
        let line = TafVersions.byline(versions[1], words, when: { _ in "20 Oct" })
        try expect(line.hasSuffix(" · Declined") && !line.contains(words("version.brings_new_card")), line)
        try expectEqual(TafVersions.declined(versions, 2, words), "Declined")
        try expectEqual(TafVersions.declined(versions, 1, words), nil)
        try expectEqual(TafVersions.declined(nil, 2, words), nil)
    },
    Test("declined with no word is the shared Declined; a declined of another shape, or blank words, is no answer") {
        func version(_ more: String) throws -> TafVersions.Version {
            let json = #"{"versions":[{"n":2,"created":"2026-10-20T09:00:00Z","live":false,"draft":"drf_v2""# + more + "}]}"
            return try AccountClient.decoder.decode(TafVersions.State.self, from: Data(json.utf8)).versions[0]
        }
        try expectEqual(try version(#","declined":true"#).declinedSaid(words), words("coach.answer.declined_short"))
        try expectEqual(try version(#","declined":"yes","declined_words":"Declined""#).declinedSaid(words), nil)
        try expectEqual(try version(#","declined":true,"declined_words":"  ""#).declinedWords, nil)
        try expect(TafVersions.byline(try version(""), words, when: { _ in "x" }).contains(words("version.brings_new_card")), "not declined: as before")
    },
    Test("a declined version offers no Try it, Install or Approve on my phone, and Coach's card says its word in place of a yes") {
        let page = try String(contentsOfFile: "Sources/App/taf/TafView.swift", encoding: .utf8)
        for pin in ["            if !v.live, !v.declined, model.startsTrials, model.trial == nil {",
                    "            if !v.live, !v.declined, model.installsVersions {",
                    "            } else if !v.live, !v.declined, model.asksPhoneForVersions, model.trial == nil,"] {
            try expect(page.contains(pin), pin)
        }
        let coach = try String(contentsOfFile: "Sources/App/coach/CoachView.swift", encoding: .utf8)
        try expect(coach.contains("            if let said = TafVersions.declined(pages.versionList, version, words) {"))
        try expect(coach.contains(".task(id: version) { await pages.knob.load(words: words); await pages.loadVersions() }"))
    },
]
