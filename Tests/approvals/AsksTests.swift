import Foundation

private let phone = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_mac",
                            approvalMode: "phone")
private let taken = #"{"id":"ask_1","status":"open","expires_at":"2026-12-15T04:00:00Z"}"#

/// The ask's `{method, url, body}` as sent, read back.
private func wire(_ ask: Ask?) throws -> [String: String] {
    guard let ask, let object = try JSONSerialization.jsonObject(with: ask.body) as? [String: String] else {
        throw KIFFError.unreadable
    }
    return object
}

/// A vector url's path, query and fragment, as the request this Mac would make names them; nil for one that isn't
/// an address.
private func pathOf(_ url: String) -> String? {
    guard let scheme = url.range(of: "://") else { return nil }
    let rest = url[scheme.upperBound...]
    return rest.firstIndex(of: "/").map { String(rest[$0...]) }
}

/// A first start as tafs cloud sends it, its batch's connection written as `connection`; `pair` false sends the draft alone.
private func firstStart(_ connection: String = #"{"name":"tafs_state","control":true}"#, pair: Bool = true) -> CoachStart.FirstStart? {
    let connect = #"{"id":"connect","method":"POST","path":"/v1/connections/batch","gateway":true,"body":{"connections":[\#(connection)]}},"#
    let draft = #"{"id":"draft","method":"POST","path":"/v1/me/agent-drafts","body":{"agent_id":"setup","cards":[{"id":"c1"}]},"cards":[{"title":"Reads","lines":["See your tafs"]}]}"#
    let scheme = pair ? "kiff.requests.v1" : "kiff.request.v1"
    let read = #"{"setup":null,"start":{"state":"to_give","scheme":"\#(scheme)","agent_id":"setup","requests":[\#(pair ? connect : "")\#(draft)]}}"#
    return CoachStart.FirstStart.read(Data(read.utf8))
}

/// The start, or a failed test when it doesn't read.
private func must(_ start: CoachStart.FirstStart?) throws -> CoachStart.FirstStart {
    guard let start = start else { throw KIFFError.unreadable }
    return start
}

let approvalsAsksTests: [Test] = [
    Test("Coach's tools step is asked on KIFF's gateway, only as the control server's tools, from a first start that's a pair") {
        let ask = try wire(Ask.coachTools(try must(firstStart())))
        try expectEqual(ask["method"], "POST")
        try expectEqual(ask["url"], "https://mcp.kiff.dev/v1/connections/batch")
        let body = try JSONSerialization.jsonObject(with: Data((ask["body"] ?? "").utf8)) as? [String: Any]
        try expect((body?["connections"] as? [[String: Any]])?.first?["name"] as? String == "tafs_state", "the start's own batch")
        // KIFF's `BatchAskable`: each connection the control server's, `control` a JSON true.
        for (why, connection) in [("not the control server's", #"{"name":"stripe"}"#), ("control false", #"{"name":"x","control":false}"#),
                                  ("control as a string", #"{"name":"x","control":"true"}"#), ("control as a number", #"{"name":"x","control":1}"#)] {
            try expect(Ask.coachTools(try must(firstStart(connection))) == nil, why)
        }
        try expect(!Asks.batchAskable(Data(#"{"connections":[]}"#.utf8)), "no connections")
        try expect(!Asks.batchAskable(Data("[]".utf8)), "not an object")
        // No key written twice, anywhere, as KIFF's noRepeatedKeys: never the last value quietly read.
        try expect(!Asks.batchAskable(Data(#"{"connections":[{"name":"a","control":false,"control":true}]}"#.utf8)), "control twice")
        try expect(!Asks.batchAskable(Data(#"{"connections":[{"name":"b"}],"connections":[{"name":"a","control":true}]}"#.utf8)), "connections twice")
        try expect(!Asks.batchAskable(Data(#"{"connections":[{"name":"a","control":true,"\u0063ontrol":true}]}"#.utf8)), "the same key, escaped")
        try expect(Asks.batchAskable(Data(#"{"connections":[{"name":"a","control":true},{"name":"b","control":true}]}"#.utf8)), "the same keys in two objects")
        // A start that sends the draft alone has no batch to ask for.
        try expect(Ask.coachTools(try must(firstStart(pair: false))) == nil, "the draft alone")
        // The gateway's other routes, and the batch on KIFF's or tafs cloud's host, are never asked.
        try expect(Ask.of(method: "POST", path: "/v1/connections", body: Data(#"{"name":"x","control":true}"#.utf8)) == nil, "one connection")
        try expectEqual(Asks.askable(method: "POST", path: "/v1/connections/batch"), .gateway)
    },
    Test("once Coach exists, the tools step is asked for the pair's batch only; never a lone batch, never Cards alone") {
        let pairConnect = #"{"id":"connect","method":"POST","path":"/v1/connections/batch","gateway":true,"body":{"connections":[{"name":"taf_task","control":true}]}}"#
        let pairDraft = #"{"id":"draft","method":"POST","path":"/v1/me/agent-drafts","body":{"agent_id":"setup","cards":[{"id":"c1"}]},"cards":[{"title":"Reads","lines":["See your tafs"]}]}"#
        let lone = #""connect":{"body":{"connections":[{"name":"taf_task","control":true}]},"lines":["Hand a task to a taf"]}"#
        let card = #""card":{"body":{"agent_id":"setup","cards":[{"id":"c1"}]},"cards":[{"title":"Reads","lines":["See your tafs"]}]}"#
        func tools(_ fields: String) -> CoachTools? {
            let answer = #"{"setup":{"id":"taf-setup"},"tools":{"# + fields + "}}"
            return CoachTools.read(Data(answer.utf8))
        }
        func asked(_ tools: CoachTools?) throws -> String? {
            guard let ask = tools?.phoneAsk else { return nil }
            let w = try wire(ask)
            try expectEqual(w["url"], "https://mcp.kiff.dev/v1/connections/batch")
            return w["body"]
        }
        // A lone batch, no Cards' draft: never asked, since no phone draws a batch alone.
        try expect(try asked(tools(#""state":"to_give","# + lone)) == nil, "a lone batch")
        // The pair (tools and Cards missing): its own batch, which the phone signs with its own draft.
        let pair = try asked(tools(#""state":"to_give","scheme":"kiff.requests.v1","agent_id":"setup","requests":["# + pairConnect + "," + pairDraft + "]"))
        try expect(pair?.contains("taf_task") == true, "the pair's batch")
        // A batch beside a Cards' draft that isn't a pair: never asked, the draft is the phone's own.
        try expect(try asked(tools(#""state":"to_give","# + lone + "," + card)) == nil, "a batch with Cards to sign")
        // Cards alone, the tools given, or a batch KIFF wouldn't take: nothing.
        try expect(try asked(tools(#""state":"to_give","# + card)) == nil, "Cards alone")
        try expect(try asked(tools(#""state":"given","# + lone)) == nil, "given")
        try expect(try asked(tools(#""state":"to_give","# + lone.replacingOccurrences(of: #""control":true"#, with: #""control":false"#))) == nil, "not the control server's")
        // tafs cloud's own answer names a key twice inside the batch: checked on the bytes as served, before any rebuild
        // keeps one of the two, so nothing is asked (pair and lone alike).
        let twiceLone = lone.replacingOccurrences(of: #""control":true"#, with: #""control":false,"control":true"#)
        try expect(try asked(tools(#""state":"to_give","# + twiceLone)) == nil, "a lone batch with a key twice")
        let twicePair = pairConnect.replacingOccurrences(of: #""control":true"#, with: #""control":false,"control":true"#)
        try expect(try asked(tools(#""state":"to_give","scheme":"kiff.requests.v1","agent_id":"setup","requests":["# + twicePair + "," + pairDraft + "]")) == nil, "a pair with a key twice")
    },
    Test("a first start whose answer names a key twice inside its batch is never asked, as served, before any rebuild") {
        let twice = #"{"name":"tafs_state","control":false,"control":true}"#
        try expect(Ask.coachTools(try must(firstStart(twice))) == nil, "the start's batch with control twice")
        try expect(Ask.coachTools(try must(firstStart())) != nil, "the same start with each key once")
    },
    Test("none of KIFF's 21 never-askable routes is ever asked: each needs a match in the askable seven, and none has one") {
        try expectEqual(Asks.neverAskable.count, 21)
        // Each route with an id or a version in its `{}`, as a request names it.
        let filled = Asks.neverAskable.map { ($0.method, $0.path.replacingOccurrences(of: "{id}", with: "x_1").replacingOccurrences(of: "{subject}", with: "u_1")) }
        for (method, path) in filled {
            try expect(Ask.of(method: method, path: path, body: Data("{}".utf8)) == nil, "\(method) \(path) was asked")
            try expect(Asks.askable(method: method, path: path) == nil, "\(method) \(path) is askable")
        }
    },
    Test("every act a phone draws is asked from this Mac exactly as the phone reads it, and nothing it never draws is") {
        let vector = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/asks-act.json"))) as? [String: Any]
        let drawn = vector?["drawn"] as? [[String: Any]] ?? []
        let never = vector?["never_drawn"] as? [[String: Any]] ?? []
        try expect(drawn.count >= 9 && never.count >= 27, "the vector's cases")
        for case_ in drawn {
            let method = case_["method"] as? String ?? "", url = case_["url"] as? String ?? "", body = case_["body"] as? String ?? ""
            let ask = try wire(Ask.of(method: method, path: pathOf(url) ?? "", body: Data(body.utf8)))
            try expect(ask == ["method": method, "url": url, "body": body], "\(url): \(ask)")
        }
        for case_ in never {
            let why = case_["why"] as? String ?? ""
            // A body KIFF didn't store, or a digest it can't read, is the phone's check: this Mac stores no digest.
            if why.contains("stored") || why.contains("digest") { continue }
            let method = case_["method"] as? String ?? "", url = case_["url"] as? String ?? "", body = case_["body"] as? String ?? ""
            guard let path = pathOf(url), let ask = Ask.of(method: method, path: path, body: Data(body.utf8)) else { continue }
            // Asked at all, it's KIFF's own host for that route: never the address the vector refuses.
            try expect(try wire(ask)["url"] != url, "\(why): \(url) was asked")
        }
    },
    Test("only KIFF's askable acts are asked: the routes it never lets an ask name are refused, and so are paths no phone draws") {
        for (method, path) in [("POST", "/v1/me/pairings"), ("DELETE", "/v1/me/devices/dev_1"), ("POST", "/v1/me/passkeys"),
                               ("POST", "/v1/keys"), ("PUT", "/v1/groups/g/members/u"), ("POST", "/v1/agents/a/grants"),
                               ("POST", "/v1/me/data-export"), ("POST", "/v1/account/delete"), ("POST", "/v1/me/asks"),
                               ("POST", "/v1/me/asks/ask_1/decline"), ("POST", "/v1/me/mandates/a%7Eb/extra-room"),
                               ("POST", "/v1/tafs/t_1/versions/2147483648/live"), ("POST", "/v1/tafs/t_1/versions/99999999999999999999/live"),
                               ("POST", "/v1/me/agent-drafts/d 1/confirm"), ("POST", "/v1/me/agent-drafts/d_1/confirm/")] {
            try expect(Ask.of(method: method, path: path, body: Data("{}".utf8)) == nil, "\(method) \(path) was asked")
        }
        try expect(Ask.of(method: "POST", path: "/v1/tafs/t_1/versions/2147483647/live", body: Data()) != nil, "the highest version")
        try expect(Ask.of(method: "POST", path: "/v1/me/mandates/\(String(repeating: "a", count: 128))/extra-room", body: Data("{}".utf8)) != nil, "a 128-character id")
        // The body is text, at most 64 KB; anything past it isn't asked.
        try expect(Ask.of(method: "POST", path: "/v1/me/mandates", body: Data([0xFF, 0xFE])) == nil, "a body that isn't text")
        try expect(Ask.of(method: "POST", path: "/v1/me/mandates", body: Data(repeating: 0x61, count: Asks.maxBody + 1)) == nil, "past the limit")
        try expect(Ask.of(method: "POST", path: "/v1/me/mandates", body: Data(repeating: 0x61, count: Asks.maxBody)) != nil, "at the limit")
    },
    Test("this Mac's own acts are asked with the request it would send: a draft confirmed and a version made live; no other act") {
        let confirm = KeyAct.confirmDraft(id: "d_1", version: "sha256:aa")
        let asked = try wire(Ask.of(confirm))
        try expectEqual(asked["url"], "https://api.kiff.dev/v1/me/agent-drafts/d_1/confirm")
        try expectEqual(asked["body"], String(data: confirm.body, encoding: .utf8))
        try expectEqual(try wire(Ask.of(.confirmTrial(id: "d_2", version: "sha256:bb")))["url"], "https://api.kiff.dev/v1/me/agent-drafts/d_2/confirm")
        try expectEqual(try wire(Ask.of(.installVersion(taf: "t_1", n: 3))), ["method": "POST", "url": "https://cloud.tafs.kiff.dev/v1/tafs/t_1/versions/3/live", "body": ""])
        try expect(Ask.of(.signOutDevice(id: "dev_1")) == nil, "a device's sign-out is never asked")
        try expect(Ask.of(.setMember(group: "g", subject: "u", role: "admin")) == nil, "a member's role is never asked")
        // `{"method","url","body"}`, in that order, the body as text byte for byte.
        // A quote, a backslash and a newline in the body: escaped as JSON writes them.
        let ask = Ask.of(method: "POST", path: "/v1/me/mandates", body: Data("x\"y\\\n".utf8)).map { String(decoding: $0.body, as: UTF8.self) }
        try expectEqual(ask, #"{"method":"POST","url":"https://api.kiff.dev/v1/me/mandates","body":"x\"y\\\u000a"}"#)
    },
    Test("going back from a version is never asked: it isn't among the askable routes, whatever the version or body") {
        for path in ["/v1/tafs/t_1/versions/4/go-back", "/v1/tafs/t_1/versions/1/go-back"] {
            try expect(Ask.of(method: "POST", path: path, body: Data()) == nil, "\(path) was asked")
            try expect(Ask.of(method: "POST", path: path, body: Data("{}".utf8)) == nil, "\(path) with a body was asked")
            try expect(Asks.askable(method: "POST", path: path) == nil, "\(path) is askable")
        }
        try expect(!Asks.askableRoutes.contains { $0.path.hasSuffix("/go-back") }, "go-back is listed")
    },
    Test("a held call's Approve once is asked with no body, naming only the hold; its other routes are never asked") {
        // KIFF's `asks.Askable` gains only approve-once (the design for approving from a computer, §1): the phone reads
        // the held call itself, by its id, and signs its own answer, so the ask carries no body.
        try expectEqual(try wire(Ask.approveOnce(heldID: "h_1")),
                        ["method": "POST", "url": "https://api.kiff.dev/v1/me/card-exceptions/h_1/approve-once", "body": ""])
        try expectEqual(Ask.approveOnce(heldID: "h_1"), Ask.of(method: "POST", path: "/v1/me/card-exceptions/h_1/approve-once", body: Data()))
        // A body is the computer's words signed as the person's: never asked, even an empty object.
        try expect(Ask.of(method: "POST", path: "/v1/me/card-exceptions/h_1/approve-once", body: Data("{}".utf8)) == nil, "a body")
        // An id the phone wouldn't read names no hold.
        for id in ["", "..", "a/b", "h 1", String(repeating: "a", count: 129)] {
            try expect(Ask.approveOnce(heldID: id) == nil, "the id \(id)")
        }
        // Change Card and Allow widen a Card, which a draft's confirm asks with its own frame; reading the hold is the
        // phone's own; a refusal needs no phone. None of them is ever asked.
        for (method, path) in [("POST", "/v1/me/card-exceptions/h_1/change-card"), ("POST", "/v1/me/card-exceptions/h_1/allow-draft"),
                               ("GET", "/v1/me/card-exceptions/h_1"), ("POST", "/v1/me/card-exceptions/h_1/reject")] {
            try expect(Ask.of(method: method, path: path, body: Data()) == nil, "\(method) \(path) was asked")
        }
        try expect(Asks.askable(method: "POST", path: "/v1/me/card-exceptions/h_1/approve-once") == .kiff, "approve-once is KIFF's")
    },
    Test("a fresh sign-in of a connection that signed out is asked at planque with its list's hash, which no other approve may carry") {
        let d = String(repeating: "a", count: 64), h = String(repeating: "b", count: 64), list = String(repeating: "e", count: 64)
        try expectEqual(try wire(Ask.planqueFresh("grt_AbCdEfGhIjKlMn-_", tenant: "t1", ownTenant: "t1", digest: d, withSHA256: list)),
                        ["method": "POST", "url": "https://planque.kiff.dev/v1/accounts/t1/grants/grt_AbCdEfGhIjKlMn-_/connect-fresh",
                         "body": #"{"digest":"\#(d)","with_sha256":"\#(list)"}"#])
        try expectEqual(try wire(Ask.planqueFresh("g_1", tenant: "t1", ownTenant: "t1", digest: d,
                                                  profile: Ask.GrantProfile(profileSHA256: h), withSHA256: list))["body"],
                        #"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h)"},"with_sha256":"\#(list)"}"#)
        try expect(Asks.askable(method: "POST", path: "/v1/accounts/t1/grants/g_1/connect-fresh") == .planque, "the fresh sign-in is planque's")
        // Another account, or a list's hash that isn't one: never asked.
        try expect(Ask.planqueFresh("g_1", tenant: "t2", ownTenant: "t1", digest: d, withSHA256: list) == nil, "another account")
        try expect(Ask.planqueFresh("g_1", tenant: "t1", ownTenant: "t1", digest: d, withSHA256: list.uppercased()) == nil, "an upper-case hash")
        // A fresh sign-in without its list's hash, and an approve with one, are never asked, as KIFF's `grantApprove` reads them.
        try expect(Ask.of(method: "POST", path: "/v1/accounts/t1/grants/g_1/connect-fresh", body: Data(#"{"digest":"\#(d)"}"#.utf8)) == nil,
                   "a fresh sign-in with no list")
        try expect(Ask.of(method: "POST", path: "/v1/accounts/t1/grants/g_1/approve",
                          body: Data(#"{"digest":"\#(d)","with_sha256":"\#(list)"}"#.utf8)) == nil, "an approve with a list")
    },
    Test("a fresh sign-in's list hashes as every app hashes it (vectors/fresh-moves.json)") {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/fresh-moves.json"))
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let cases = root?["cases"] as? [[String: Any]] ?? []
        try expect(cases.count >= 2, "the shared cases")
        for c in cases {
            let moves = (c["moves"] as? [[String: String]] ?? []).map { FreshMove(id: $0["id"] ?? "", taf: $0["taf"] ?? "") }
            try expectEqual(FreshMoves.sha256(moves, sha256: testSHA256), c["sha256"] as? String ?? "")
        }
    },
    Test("a Coach connection's approve is asked at planque with the approve body shown: hashes only, this account's own grant") {
        let d = String(repeating: "a", count: 64), h = String(repeating: "b", count: 64), w = String(repeating: "c", count: 64)
        try expectEqual(try wire(Ask.planqueGrant("grt_AbCdEfGhIjKlMn-_", tenant: "t1", ownTenant: "t1", digest: d)),
                        ["method": "POST", "url": "https://planque.kiff.dev/v1/accounts/t1/grants/grt_AbCdEfGhIjKlMn-_/approve",
                         "body": #"{"digest":"\#(d)"}"#])
        // With a profile: the profile's own hash alone. KIFF's words for it are the phone's, in its own language.
        try expectEqual(try wire(Ask.planqueGrant("g_1", tenant: "t1", ownTenant: "t1", digest: d,
                                                  profile: Ask.GrantProfile(profileSHA256: h)))["body"],
                        #"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h)"}}"#)
        try expect(Ask.of(method: "POST", path: "/v1/accounts/t1/grants/g_1/approve",
                          body: Data(#"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h)"}}"#.utf8)) != nil, "KIFF's shape is taken")
        try expect(Asks.askable(method: "POST", path: "/v1/accounts/t1/grants/g_1/approve") == .planque, "the approve is planque's")
        // Another account's grant, or no account of its own: never asked (KIFF refuses it too).
        try expect(Ask.planqueGrant("g_1", tenant: "t2", ownTenant: "t1", digest: d) == nil, "another account")
        try expect(Ask.planqueGrant("g_1", tenant: "", ownTenant: "", digest: d) == nil, "no account")
        for id in ["", "..", "a/b", "g 1", String(repeating: "a", count: 129)] {
            try expect(Ask.planqueGrant(id, tenant: "t1", ownTenant: "t1", digest: d) == nil, "the id \(id)")
        }
        // Only hashes, as KIFF's `GrantApproveAskable`: a digest that isn't 64 lower-case hex, no body, another field, a key
        // twice, KIFF's words or their language in the profile, are never asked.
        let path = "/v1/accounts/t1/grants/g_1/approve"
        for body in ["", "{}", #"{"digest":"\#(d.uppercased())"}"#, #"{"digest":"\#(d.dropLast())"}"#,
                     #"{"digest":"\#(d)","text":"Approve all"}"#, #"{"digest":"\#(d)","digest":"\#(h)"}"#,
                     #"{"digest":"\#(d)","kiff_profile":{}}"#,
                     #"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h)","words_sha256":"\#(w)"}}"#,
                     #"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h)","words_lang":"fr"}}"#,
                     #"{"digest":"\#(d)","kiff_profile":{"profile_sha256":"\#(h.uppercased())"}}"#] {
            try expect(Ask.of(method: "POST", path: path, body: Data(body.utf8)) == nil, "the body \(body)")
        }
        try expect(Ask.planqueGrant("g_1", tenant: "t1", ownTenant: "t1", digest: "nothex") == nil, "a digest that isn't one")
        // Nothing else of planque's is askable: the sites' approve, a sign-in, a removal, a read.
        for (method, p) in [("POST", "/v1/accounts/t1/grants/g_1/sites/approve"), ("POST", "/v1/accounts/t1/grants/g_1/sign-in"),
                            ("DELETE", "/v1/accounts/t1/grants/g_1"), ("GET", "/v1/accounts/t1/grants")] {
            try expect(Ask.of(method: method, path: p, body: Data(#"{"digest":"\#(d)"}"#.utf8)) == nil, "\(method) \(p) was asked")
        }
        // Five stale asks in an hour: KIFF's 429 is read as its own refusal.
        try expectEqual(AskRefused(status: 429, body: Data(#"{"error":"asks_stale"}"#.utf8)), .staleCapped)
    },
    Test("only a phone session with a tenant and a device key asks; KIFF's phone reads as view for everything else") {
        try expect(Asks.mayAsk(approvalMode: "phone", tenant: "t1", hasDeviceKey: true), "phone")
        try expect(!Asks.mayAsk(approvalMode: "view", tenant: "t1", hasDeviceKey: true), "view")
        try expect(!Asks.mayAsk(approvalMode: "passkey", tenant: "t1", hasDeviceKey: true), "passkey")
        try expect(!Asks.mayAsk(approvalMode: "phone", tenant: "", hasDeviceKey: true), "no tenant")
        try expect(!Asks.mayAsk(approvalMode: "phone", tenant: "t1", hasDeviceKey: false), "no device key")
        let me = try JSONDecoder().decode(Me.self, from: Data(#"{"tenant_slug":"t1","approval_mode":"phone"}"#.utf8))
        try expect(me.viewOnly && me.asksPhone, "phone approves nothing itself, and asks")
        let view = try JSONDecoder().decode(Me.self, from: Data(#"{"tenant_slug":"t1","approval_mode":"view"}"#.utf8))
        try expect(view.viewOnly && !view.asksPhone, "view")
    },
    Test("an ask is signed over its own bytes at KIFF's asks route and sent; KIFF's 201 must name an id and an end", awaiting: {
        let transport = CannedTransport([(201, taken)])
        var signed: Data?
        let sent = try await AsksClient(transport: transport, session: phone)
            .send(Ask.of(.installVersion(taf: "t_1", n: 3)), hasDeviceKey: true) { signed = $0; return "t=x,v1=sig" }
        try expectEqual(sent, .asked(Asked(id: "ask_1", status: .open, expiresAt: "2026-12-15T04:00:00Z")))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/me/asks"])
        try expectEqual(transport.sent[0].body, signed)
        try expectEqual(transport.sent[0].headers["KIFF-Device-Signature"], "t=x,v1=sig")
        try expectEqual(transport.sent[0].headers["Authorization"], "Bearer tok")
        // No end, an end that isn't a time, or an id the phone wouldn't read: not KIFF's answer.
        for body in [#"{"id":"ask_1","status":"open"}"#, #"{"id":"ask_1","status":"open","expires_at":"soon"}"#,
                     #"{"id":"..","status":"open","expires_at":"2026-12-15T04:00:00Z"}"#, #"{"id":"a/b","status":"open","expires_at":"2026-12-15T04:00:00Z"}"#] {
            let answer = try await AsksClient(transport: CannedTransport([(201, body)]), session: phone)
                .send(Ask.of(.installVersion(taf: "t_1", n: 3)), hasDeviceKey: true) { _ in "h" }
            try expectEqual(answer, .unexpected)
        }
    }),
    Test("nothing is sent for a session that may not ask or an act no phone is asked for; KIFF's refusals are read", awaiting: {
        let none = CannedTransport([])
        let view = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil, approvalMode: "view")
        let asView = try await AsksClient(transport: none, session: view).send(Ask.of(.installVersion(taf: "t", n: 1)), hasDeviceKey: true) { _ in "h" }
        try expectEqual(asView, .notAsked)
        let notAnAsk = try await AsksClient(transport: none, session: phone).send(Ask.of(.signOutDevice(id: "d")), hasDeviceKey: true) { _ in "h" }
        try expectEqual(notAnAsk, .notAsked)
        try expect(none.sent.isEmpty, "nothing sent")
        let refusals: [(Int, String, AskSent)] = [
            (409, #"{"error":"ask_open"}"#, .refused(.askOpen)), (403, #"{"error":"asks_paused"}"#, .refused(.paused)),
            (403, #"{"error":"asks_paused","phone_name":"Sam's iPhone"}"#, .refused(.paused, phoneName: "Sam's iPhone")),
            (403, #"{"error":"view_only"}"#, .refused(.viewOnly)), (400, #"{"error":"not_askable"}"#, .refused(.notAskable)),
            (503, "", .refused(.unavailable)), (403, #"{"error":"other"}"#, .refused(.other)), (401, "", .signedOut),
        ]
        for (status, body, want) in refusals {
            let got = try await AsksClient(transport: CannedTransport([(status, body)]), session: phone)
                .send(Ask.of(.installVersion(taf: "t", n: 1)), hasDeviceKey: true) { _ in "h" }
            try expectEqual(got, want)
        }
    }),
    Test("an ask is read again at its own path; an answer about another ask is none, and a word not known waits on", awaiting: {
        let asked = Asked(id: "ask_1", status: .open, expiresAt: "2026-12-15T04:00:00Z")
        let transport = CannedTransport([(200, #"{"id":"ask_1","status":"done","expires_at":"2026-12-15T04:00:00Z"}"#),
                                         (200, #"{"id":"ask_2","status":"done","expires_at":"2026-12-15T04:00:00Z"}"#),
                                         (200, #"{"id":"ask_1","status":"thinking","expires_at":"2026-12-15T04:00:00.5Z"}"#),
                                         (401, ""), (500, "")])
        let client = AsksClient(transport: transport, session: phone)
        let done = try await client.check(asked)
        try expectEqual(done, .now(Asked(id: "ask_1", status: .done, expiresAt: "2026-12-15T04:00:00Z")))
        let another = try await client.check(asked)
        try expectEqual(another, .unexpected)
        guard case .now(let later) = try await client.check(asked) else { throw KIFFError.unreadable }
        try expect(later.status == .notKnown && !later.status.isOver, "a word not known is never done, and waits on")
        let out = try await client.check(asked)
        try expectEqual(out, .signedOut)
        let refused = try await client.check(asked)
        try expectEqual(refused, .unexpected)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, Array(repeating: "GET /v1/me/asks/ask_1", count: 5))
        try expect([AskStatus.done, .declined, .expired, .ended].allSatisfy(\.isOver) && !AskStatus.open.isOver, "over")
    }),
    Test("an ask's end is a time as RFC 3339 writes one, the same 22 shapes the Linux and Windows cores take and refuse") {
        let cases: [(String, Bool)] = [
            ("2026-12-15T01:05:00Z", true), ("2026-12-15T01:00:00.123456789Z", true), ("2026-12-15T01:00:00.000000007Z", true),
            ("2026-12-15T01:00:00.1Z", true), ("2026-12-15T02:00:00+01:00", true), ("2026-12-14T15:30:00-09:30", true),
            ("9999-12-31T23:59:59.999999999Z", true), ("2026-12-15 01:00:00Z", true), ("2026-12-15t01:00:00z", true),
            ("2026-12-15T01:00:60Z", true), ("2026-12-15T01:00:00-00:00", true),
            ("2026-12-15T01:00:00", false), ("2026-12-15T01:00Z", false), ("2026-12-15", false), ("12/15/2026 01:00:00", false),
            ("Tue, 15 Dec 2026 01:00:00 GMT", false), ("2026-12-15T01:00:00+0100", false), ("2026-12-15T01:00:00.Z", false),
            (" 2026-12-15T01:00:00Z", false), ("2026-02-30T01:00:00Z", false), ("2026-12-15T25:00:00Z", false), ("soon", false),
        ]
        for (end, time) in cases {
            let body = Data(#"{"id":"ask_1","status":"open","expires_at":"\#(end)"}"#.utf8)
            try expect((Asked.read(body) != nil) == time, end)
        }
        // A leap year's 29 February is a day; another year's isn't.
        try expect(Asked.isTime("2028-02-29T00:00:00Z") && !Asked.isTime("2026-02-29T00:00:00Z"), "29 February")
    },
]
