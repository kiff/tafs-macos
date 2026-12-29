import Foundation

/// Home's `last_result` for each taf (kiff/tafs#4215): each way it can end reads apart, and none that didn't come reads "Nothing yet".
private func taf(_ field: String) throws -> Home.Taf {
    let json = #"{"tafs":[{"id":"taf-1","name":"Refunds","kiff_agent":"a1","color":0,"state":"live""# + field + "}]}"
    return try AccountClient.decoder.decode(Home.Page.self, from: Data(json.utf8)).tafs[0]
}

let homeLastResultTests: [Test] = [
    Test("Home's last result reads apart: not sent, not run, a line, why it stopped, only when it ran, and one that doesn't read") {
        try expect(try taf("").homeResult == nil, "not sent: the Overview reads the runs as before")
        try expectEqual(try taf(#","last_result":null"#).homeResult, .notRun)
        try expectEqual(try taf(#","last_result":{"at":"2026-12-29T06:00:00Z","line":"3 payments, €412 in all","error":null}"#).homeResult,
                        .ran(at: ISO8601DateFormatter().date(from: "2026-12-29T06:00:00Z"), line: "3 payments, €412 in all", error: nil))
        try expectEqual(try taf(#","last_result":{"error":"Stripe needs you to sign in again","line":"  "}"#).homeResult,
                        .ran(at: nil, line: nil, error: "Stripe needs you to sign in again"))
        try expect(try taf(#","last_result":"yesterday""#).homeResult == nil, "a value this app can't read: as not sent, never Nothing yet")
    },
    Test("the Overview's words for it: the line, else why it stopped, else when it ran; Nothing yet only where it hasn't run") {
        let w = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(HomeLastResult.notRun.words(w, time: { _ in "06:00" }), w("overview.nothing_yet"))
        try expectEqual(HomeLastResult.ran(at: nil, line: "3 payments", error: "x").words(w, time: { _ in "06:00" }), "3 payments")
        try expectEqual(HomeLastResult.ran(at: nil, line: nil, error: "Stopped").words(w, time: { _ in "06:00" }), "Stopped")
        try expectEqual(HomeLastResult.ran(at: Date(), line: nil, error: nil).words(w, time: { _ in "06:00" }), w("people.last_ran", ["time": "06:00"]))
        try expectEqual(HomeLastResult.ran(at: nil, line: nil, error: nil).words(w, time: { _ in "06:00" }), "–")
    },
]
