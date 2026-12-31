import Foundation

/// A grant as planque serves it alone, its digest marked as `GrantDigest.check` would.
private func grant(_ json: String, matches: Bool? = true) throws -> AppConnections.Grant {
    var grant = try AccountClient.decoder.decode(AppConnections.Grant.self, from: Data(json.utf8))
    grant.digestMatches = matches
    return grant
}

private func body(_ ready: FreshSignIn.Ready?) throws -> [String: String] {
    guard let ready, let object = try JSONSerialization.jsonObject(with: ready.ask.body) as? [String: String] else {
        throw KIFFError.unreadable
    }
    return object
}

private let d = String(repeating: "a", count: 64)
private let fresh = #"{"id":"g_9","status":"needs_reconnect","vendor":"Stripe","digest":"\#(String(repeating: "a", count: 64))","reconnect":"fresh","fresh_moves":[{"id":"g_9","taf":"Refunds"},{"id":"g_2","taf":""},{"id":"g_3","taf":"Invoices"}]}"#

let freshSignInTests: [Test] = [
    Test("Sign in again on a connection planque marks fresh asks the phone for planque's new sign-in over the list it brings back, by its hash") {
        let ready = FreshSignIn.ready(try grant(fresh), tenant: "t1", sha256: testSHA256)
        let moves = [FreshMove(id: "g_9", taf: "Refunds"), FreshMove(id: "g_2", taf: ""), FreshMove(id: "g_3", taf: "Invoices")]
        try expectEqual(try body(ready)["url"], "https://planque.kiff.dev/v1/accounts/t1/grants/g_9/connect-fresh")
        try expectEqual(try body(ready)["body"],
                        #"{"digest":"\#(d)","with_sha256":"\#(FreshMoves.sha256(moves, sha256: testSHA256))"}"#)
        // The person reads the others, each by its taf's name, this connection left out.
        try expectEqual(ready?.others, [FreshMove(id: "g_2", taf: ""), FreshMove(id: "g_3", taf: "Invoices")])
        // Another account's tenant is never asked.
        try expect(FreshSignIn.ready(try grant(fresh), tenant: "", sha256: testSHA256) == nil, "no account")
    },
    Test("nothing is asked over a list that isn't planque's whole, a digest that doesn't match, or a grant planque doesn't mark fresh") {
        try expect(FreshSignIn.ready(nil, tenant: "t1", sha256: testSHA256) == nil, "no grant read")
        try expect(FreshSignIn.ready(try grant(fresh, matches: false), tenant: "t1", sha256: testSHA256) == nil, "a digest that doesn't match")
        try expect(FreshSignIn.ready(try grant(fresh, matches: nil), tenant: "t1", sha256: testSHA256) == nil, "a digest not checked")
        let same = fresh.replacingOccurrences(of: #""reconnect":"fresh","#, with: "")
        try expect(FreshSignIn.ready(try grant(same), tenant: "t1", sha256: testSHA256) == nil, "signed in again on the same account")
        let none = fresh.replacingOccurrences(of: #","fresh_moves":[{"id":"g_9","taf":"Refunds"},{"id":"g_2","taf":""},{"id":"g_3","taf":"Invoices"}]"#, with: "")
        try expect(FreshSignIn.ready(try grant(none), tenant: "t1", sha256: testSHA256) == nil, "no list served")
        let empty = fresh.replacingOccurrences(of: #"[{"id":"g_9","taf":"Refunds"},{"id":"g_2","taf":""},{"id":"g_3","taf":"Invoices"}]"#, with: "[]")
        try expect(FreshSignIn.ready(try grant(empty), tenant: "t1", sha256: testSHA256) == nil, "an empty list")
        // An entry with no id is left out on read, so its hash would name another list than planque's.
        let holed = fresh.replacingOccurrences(of: #"{"id":"g_2","taf":""}"#, with: #"{"taf":"no id"}"#)
        let read = try grant(holed)
        try expect(read.freshMoves?.count == 2 && !read.freshMovesWhole, "read, and marked not whole")
        try expect(FreshSignIn.ready(read, tenant: "t1", sha256: testSHA256) == nil, "a list not read whole")
        try expect(try grant(fresh).freshMovesWhole, "a whole list is whole")
    },
]
