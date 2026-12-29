import Foundation

/// An app's page as drawn: what waits on this person (`needs`), the connections signed out first
/// (`needs_you`), and the requests nobody finished (`unfinished`), each read on its own.
private func app(_ fields: String) throws -> Apps.App {
    try AccountClient.decoder.decode(Apps.App.self, from: Data((#"{"entry":"stripe@3","name":"Stripe","state":"connected""# + fields + "}").utf8))
}
private let out = #"{"grant":"g-1","taf":{"id":"taf-1","name":"Refunds"},"health":{"status":"needs_reconnect","words":"Signed out"},"since":"2026-12-01","needs_you":true}"#
private let other = #"{"grant":"g-2","taf":{"id":"taf-2","name":"Payouts"},"health":{"status":"needs_reconnect","words":"Signed out"}}"#
private let fine = #"{"grant":"g-3","taf":{"id":"taf-3","name":"Chargebacks"},"health":{"status":"connected","words":"Connected"}}"#
private let half = #"{"grant":"g-4","taf":{"id":"taf-1","name":"Refunds"},"health":{"status":"approved","words":"Approved, not signed in"}}"#

let appPageTests: [Test] = [
    Test("an app's row says what waits on this person in tafs cloud's words, and nothing where the count doesn't read or is none") {
        try expectEqual(try app(#","needs":{"n":2,"words":"2 tafs need you to sign in"}"#).needs?.words, "2 tafs need you to sign in")
        try expect(try app("").needs == nil, "not sent")
        try expect(try app(#","needs":{"n":0,"words":"Nothing"}"#).needs == nil, "none waits: nothing said")
        try expect(try app(#","needs":{"n":"two","words":"x"}"#).needs == nil, "a count that doesn't read: nothing said, and the row reads")
    },
    Test("a connection offers its own Sign in again only where tafs cloud says it waits on this person; signed out and somebody else's has none") {
        let page = try app(",\"connections\":[\(out),\(other),\(fine)]")
        try expectEqual(page.connections.map(\.needsYou), [true, false, false])
        try expectEqual(page.listed.map(\.grant), ["g-1", "g-2", "g-3"])
        try expect(!(try app(#","connections":[{"grant":"g-9","taf":{"id":"t","name":"T"},"needs_you":"yes"}]"#).connections[0].needsYou), "anything but true is false")
    },
    Test("Not finished: each request with its taf and planque's words, once by its grant, one that doesn't read left out, and none above it too") {
        let blank = #"{"grant":"","taf":{"id":"taf-1","name":"Refunds"}}"#
        let noTaf = #"{"grant":"g-5"}"#
        let request = #"{"grant":"g-4","taf":{"id":"taf-1","name":"Refunds"},"words":"Approved, not signed in"}"#
        let page = try app(",\"connections\":[\(out),\(half),\(fine)],\"unfinished\":[\(request),\(blank),\(noTaf),\(request)]")
        try expectEqual(page.unfinished.map(\.grant), ["g-4"])
        try expectEqual(page.unfinished.first?.taf.name, "Refunds")
        try expectEqual(page.unfinished.first?.words, "Approved, not signed in")
        try expectEqual(page.listed.map(\.grant), ["g-1", "g-3"])
        try expect(try app("").unfinished.isEmpty && (try app(#","unfinished":{"grant":"g"}"#)).unfinished.isEmpty, "none, or a list of another shape: none")
    },
]
