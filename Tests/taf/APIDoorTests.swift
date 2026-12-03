import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)

private let apiDoor = #"""
{"door":{"id":"d9","app":"api","kind":"api","label":"Acme ERP","open":false,"address":"/v1/doors/d9/work","proof":"proven","how":"by its key",
 "keys":[{"id":"k1","name":"Production","last4":"a1b2","made_at":"2026-11-20T09:00:00Z","last_used_at":"2026-11-22T10:00:00Z"},{"id":"k2","last4":"c3d4","made_at":"2026-11-21T09:00:00Z"}],
 "today":4,"limit":100,"resting":false,"last_request":{"status":"done","at":"2026-11-22T10:00:00Z","words":" Done "}}}
"""#

let tafAPIDoorTests: [Test] = [
    Test("a door Coach drafted reads as the iPad's DoorDraft, from its own path; one it can't draw is none, a used one says so", awaiting: {
        let answer = #"{"draft_id":"dd/1","body":{"kind":"api","draft":{"name":" Shop site ","fields":[{"name":"order","type":"string"},{"name":"reason","type":"enum","values":["refund","exchange"]}],"job":"Answer a customer's refund request","outcomes":["done","needs_you"],"text":true}}}"#
        let transport = CannedTransport([(200, answer), (200, #"{"draft_id":"d2","body":{"kind":"slack","draft":{"name":"x","job":"y"}}}"#),
                                         (200, #"{"draft_id":"d3","body":{"kind":"api","draft":{"name":"Shop","job":"  "}}}"#),
                                         (410, #"{"error":"draft_used","words":"A door was already made from this draft."}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        guard let draft = try await cloud.doorDraft(of: "taf 1", draft: "dd/1") else { throw Failure(description: "not read") }
        try expectEqual(transport.sent[0].method + " " + transport.sent[0].path, "GET /v1/tafs/taf%201/doors/drafts/dd%2F1")
        try expectEqual(draft.id, "dd/1")
        try expectEqual(draft.name, "Shop site")
        try expectEqual(draft.fields.map(DoorDraft.line), ["order · string", "reason · refund | exchange"])
        try expectEqual(draft.outcomes, ["done", "needs_you"])
        try expectEqual(draft.text, true)
        // A field that doesn't read is no longer left out: the draft is refused (the next test).
        let other = try await cloud.doorDraft(of: "t", draft: "d2")
        try expect(other == nil, "only an API door's draft is drawn")
        let noJob = try await cloud.doorDraft(of: "t", draft: "d3")
        try expect(noJob == nil, "a draft with no job is none")
        do { _ = try await cloud.doorDraft(of: "t", draft: "d4"); throw Failure(description: "read") } catch {
            try expect(DoorDraft.isUsed(error), "a used draft is told apart")
            try expectEqual((error as? CloudRefusal)?.words, "A door was already made from this draft.")
        }
    }),
    Test("an API door reads its keys' last four and times, and its last request in tafs cloud's words only") {
        struct Answer: Decodable { let door: TafDoors.Door }
        let door = try AccountClient.decoder.decode(Answer.self, from: Data(apiDoor.utf8)).door
        try expectEqual(door.keys.map(\.shownName), ["Production", "…c3d4"])
        try expectEqual(door.keys[0].lastUsedAt, "2026-11-22T10:00:00Z")
        try expectEqual(door.keys[1].lastUsedAt, nil)
        try expectEqual(door.lastRequest?.shownWords, "Done")
        let bare = try AccountClient.decoder.decode(TafDoors.Door.LastRequest.self, from: Data(#"{"status":"failed","at":"x","words":"  "}"#.utf8))
        try expectEqual(bare.shownWords, nil)
    },
    Test("an API door's Reopen, Revoke and Remove are the iPad's exact requests, signed on the key as a removal is") {
        let reopen = KeyAct.reopenAPIDoor(taf: "taf/1", door: "d9")
        try expectEqual(reopen.method + " " + reopen.path, "PATCH /v1/tafs/taf%2F1/doors/d9")
        try expectEqual(String(decoding: reopen.body, as: UTF8.self), #"{"open":true}"#)
        let revoke = KeyAct.revokeAPIDoorKey(taf: "t", door: "d9", key: "k/1")
        try expectEqual(revoke.method + " " + revoke.path, "DELETE /v1/tafs/t/doors/d9/keys/k%2F1")
        try expectEqual(revoke.body, Data())
        let remove = KeyAct.removeAPIDoor(taf: "t", door: "d9")
        try expectEqual(remove.method + " " + remove.path, "DELETE /v1/tafs/t/doors/d9")
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        try expectEqual(revoke.title(words, device: "Production"), "Revoke “Production”")
    },
    Test("tafs cloud gets the act's own request with the key's assertion, and its door when it answers one", awaiting: {
        let transport = CannedTransport([(200, apiDoor), (200, #"{"revoked":"k1"}"#), (403, #"{"error":"x","code":"critical_key_required"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let reopened = try await cloud.signedDoorChange(.reopenAPIDoor(taf: "t", door: "d9"), assertion: "t=1,a=x")
        try expectEqual(reopened?.id, "d9")
        try expectEqual(transport.sent[0].headers[Passkeys.headerName], "t=1,a=x")
        try expectEqual(transport.sent[0].headers["Content-Type"], "application/json")
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), #"{"open":true}"#)
        let revoked = try await cloud.signedDoorChange(.revokeAPIDoorKey(taf: "t", door: "d9", key: "k1"), assertion: "t=2,a=y")
        try expectEqual(revoked, nil)
        try expectEqual(transport.sent[1].headers["Content-Type"], nil)
        do { _ = try await cloud.signedDoorChange(.removeAPIDoor(taf: "t", door: "d9"), assertion: "t=3,a=z"); throw Failure(description: "taken") } catch is CloudRefusal {}
    }),
]

/// The API instructions (`APIInstructions`), as the iPad's `testAnAPIDoorsLinesNeverCarryTheKey`: the endpoint is whole
/// and only ever on tafs cloud's own host, over HTTPS; the example never holds a key.
let tafAPIInstructionsTests: [Test] = [
    Test("the endpoint is the door's address on tafs cloud, and the example reads the key from the caller's own secret") {
        try expectEqual(APIInstructions.endpoint("/v1/doors/api/door_ord7/requests"), "https://cloud.tafs.kiff.dev/v1/doors/api/door_ord7/requests")
        let example = APIInstructions.example(endpoint: APIInstructions.endpoint("/v1/doors/api/door_ord7/requests"))
        try expect(example.contains("$TAFS_API_KEY"), "the caller's own secret")
        try expect(example.contains("https://cloud.tafs.kiff.dev/v1/doors/api/door_ord7/requests"), "the endpoint")
        try expect(!example.contains("tafs_api_"), "never a key")
    },
    Test("the shared rule's exact cases: the path is kept only when plain, on tafs cloud's own address, never a query or fragment") {
        // The rule every app matches (`vectors/api-door-endpoint.json`'s `exact`, in kiff/tafs).
        let base = URL(string: "https://cloud.test")!
        for (address, shown) in [
            ("/v1/doors/api/door_ord7/requests", "https://cloud.test/v1/doors/api/door_ord7/requests"),
            ("v1/x", "https://cloud.test/v1/x"),
            ("https://cloud.test/v1/x", "https://cloud.test/v1/x"),
            ("https://CLOUD.test/v1/x", "https://cloud.test/v1/x"),
            ("http://cloud.test/v1/x", "https://cloud.test/v1/x"),
            ("https://cloud.test:8443/v1/x", "https://cloud.test/v1/x"),
            ("https://me@cloud.test/v1/x", "https://cloud.test/v1/x"),
            ("https://cloud.test.evil.example/v1/x", "https://cloud.test/v1/x"),
            ("https://evil.example/v1/x", "https://cloud.test/v1/x"),
            ("/v1/x?a=1", "https://cloud.test/v1/x"),
            ("/v1/x#top", "https://cloud.test/v1/x"),
            ("/v1/x$(id)", "https://cloud.test/"),
            ("/v1/x;id", "https://cloud.test/"),
            ("/v1/x&id", "https://cloud.test/"),
            ("/v1/x'id'", "https://cloud.test/"),
            ("/v1/x$IFS!*+,=", "https://cloud.test/"),
            ("/v1/x%20y", "https://cloud.test/"),
        ] {
            try expectEqual(APIInstructions.endpoint(address, base: base), shown)
        }
        try expectEqual(APIInstructions.endpoint("/v1/x", base: URL(string: CloudClient.base)!), "https://cloud.tafs.kiff.dev/v1/x")
        try expectEqual(APIInstructions.endpoint("$(id)"), "https://cloud.tafs.kiff.dev/")
    },
    Test("a hostile address always stays on tafs cloud's host, over HTTPS, with a plain path and no query or fragment") {
        let base = URL(string: "https://cloud.test")!
        for address in ["/v1/x`id`", "/v1/x$(curl$IFS-T$IFS~/.ssh/id_rsa$IFS//evil.example)", "foo:x@evil.example/v1/x",
                        "mailto:a@evil.example", "//evil.example/v1/x", "\\\\evil.example\\x", "/v1/x y", "/v1/x\nid",
                        "javascript:alert(1)", "", "@evil.example/x", "https://evil.example@cloud.test.evil.example/"] {
            let shown = APIInstructions.endpoint(address, base: base)
            guard let url = URLComponents(string: shown) else { throw Failure(description: "\(address) → \(shown)") }
            try expect(url.scheme == "https" && url.host == "cloud.test" && url.port == nil && url.user == nil, "\(address) → \(shown)")
            try expect(url.query == nil && url.fragment == nil && APIInstructions.isPlainPath(url.percentEncodedPath.isEmpty ? "/" : url.percentEncodedPath),
                       "\(address) → \(shown)")
        }
        let example = APIInstructions.example(endpoint: "https://cloud.test/v1/x")
        try expect(example.hasPrefix("curl -X POST 'https://cloud.test/v1/x' \\"), example)
        try expect(!APIInstructions.example(endpoint: "https://x/'$(id)'").contains("'$(id)'"), "a quote can't close the quoting")
    },
]

/// New key on the security key (`KeyAct.newAPIDoorKey`, the iPad's `DoorsModel.newKey`), and a Slack door's subscription
/// stopped on planque's safe route (`PlanqueClient.Safe.deleteTrigger`, the iPad's `unsubscribe`).
let tafNewKeyTests: [Test] = [
    Test("New key is tafs cloud's POST to the door's keys, with the name as the only field, signed as sent") {
        let act = KeyAct.newAPIDoorKey(taf: "taf/1", door: "api-7", name: "ERP / production")
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/tafs/taf%2F1/doors/api-7/keys")
        try expectEqual(String(decoding: act.body, as: UTF8.self), #"{"name":"ERP / production"}"#)
    },
    Test("a new key's name is what was typed, trimmed and at most 60, else the door's own name") {
        try expectEqual(APIInstructions.keyName("  ", door: "Order system"), "Order system")
        try expectEqual(APIInstructions.keyName(" ERP staging ", door: "Order system"), "ERP staging")
        try expectEqual(APIInstructions.keyName(String(repeating: "k", count: 90), door: "x").count, 60)
    },
    Test("the issued key reads with its id, last four and time, and an answer without a key is unreadable") {
        let key = try AccountClient.decoder.decode(CloudClient.IssuedKey.self, from: Data(
            #"{"id":"k3","key":"tafs_api_abc123","last4":"c123","made_at":"2026-11-24T01:00:00Z"}"#.utf8))
        try expectEqual(key.key, "tafs_api_abc123")
        try expectEqual(key.last4, "c123")
    },
    Test("a Slack door's subscription is stopped with planque's DELETE of its trigger, a safe route") {
        let route = PlanqueClient.Safe.deleteTrigger(grant: "g/1", trigger: "t 2")
        try expectEqual(route.method, "DELETE")
        try expectEqual(route.path, "grants/g%2F1/triggers/t%202")
    },
]

/// Coach's drafted door approved on the security key (`KeyAct.addDraftedAPIDoor`, the iPad's `approveDoorDraft`): the
/// draft's `body`, canonical (RFC 8785, the iPad's `JCS`), is what's signed and sent, and the answer is the door and
/// its first key.
let tafDraftedDoorTests: [Test] = [
    Test("the draft keeps tafs cloud's body in canonical form, and the act sends exactly those bytes to the doors") {
        let answer = #"{"draft_id":"dd-1","made_at":"2026-11-24T03:00:00Z","body":{"kind":"api","draft_id":"dd-1","draft":{"text":false,"name":"ERP","job":"File invoices","fields":[{"type":"string","name":"invoice"}],"outcomes":["filed"]}}}"#
        guard let draft = try DoorDraft.read(Data(answer.utf8)) else { throw Failure(description: "no draft") }
        try expectEqual(draft.id, "dd-1")
        let canonical = #"{"draft":{"fields":[{"name":"invoice","type":"string"}],"job":"File invoices","name":"ERP","outcomes":["filed"],"text":false},"draft_id":"dd-1","kind":"api"}"#
        try expectEqual(String(decoding: draft.body, as: UTF8.self), canonical)
        let act = KeyAct.addDraftedAPIDoor(taf: "taf/1", body: draft.body)
        try expectEqual(act.method, "POST")
        try expectEqual(act.path, "/v1/tafs/taf%2F1/doors")
        try expectEqual(act.body, draft.body)
    },
    Test("a drafted door is offered only when what's signed is all drawn: a field that doesn't read or an unknown key refuses it") {
        func answer(_ draft: String, extra: String = "") -> Data {
            Data(#"{"draft_id":"dd-1","body":{"kind":"api","draft_id":"dd-1"\#(extra),"draft":\#(draft)}}"#.utf8)
        }
        let ok = #"{"text":false,"name":"ERP","job":"File invoices","fields":[{"type":"string","name":"invoice","max":64},{"type":"enum","name":"kind","values":["a","b"]}],"outcomes":["filed"]}"#
        try expect(try DoorDraft.read(answer(ok)) != nil, "every key drawn: offered")
        // A field that doesn't read: before, left out of the drawing but still signed.
        let badField = ok.replacingOccurrences(of: #"{"type":"string","name":"invoice","max":64}"#, with: #"{"type":"string","name":7}"#)
        try expect(try DoorDraft.read(answer(badField)) == nil, "a field that doesn't read")
        // A key the drawing doesn't know, on a field, on the draft and on the body.
        let fieldKey = ok.replacingOccurrences(of: #""max":64"#, with: #""max":64,"forward_to":"https://x.test""#)
        try expect(try DoorDraft.read(answer(fieldKey)) == nil, "an unknown field key")
        let draftKey = ok.replacingOccurrences(of: #""text":false,"#, with: #""text":false,"webhook":"https://x.test","#)
        try expect(try DoorDraft.read(answer(draftKey)) == nil, "an unknown draft key")
        try expect(try DoorDraft.read(answer(ok, extra: #","scopes":["admin"]"#)) == nil, "an unknown body key")
        let badOutcome = ok.replacingOccurrences(of: #"["filed"]"#, with: #"["filed",3]"#)
        try expect(try DoorDraft.read(answer(badOutcome)) == nil, "an outcome that doesn't read")
    },
    Test("the shared contract's drafted door, and the shared vector's cases on it: offered only when every key is drawn") {
        // kiff/tafs vectors/door-draft-keys.json's cases, set on contracts/doors-api-draft.json's answer. Until that vector
        // is at this app's pin, the same cases are written here; once it is, they're read from it (`sharedCases`).
        let contract = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/doors-api-draft.json"))
        guard let top = try JSONSerialization.jsonObject(with: contract) as? [String: Any], let answer = top["answer"] else {
            throw Failure(description: "the contract's answer")
        }
        typealias Case = (name: String, set: [String: Any], ok: Bool)
        let cases: [Case] = [
            ("tafs cloud's draft as it is", [:], true),
            ("the copy beside the body changed: never what's drawn", ["/draft/name": "Something else"], true),
            ("a string field with no max", ["/body/draft/fields/0": ["name": "order", "type": "string"]], true),
            ("a number field", ["/body/draft/fields/0": ["name": "count", "type": "number"]], true),
            ("no fields, no outcomes, no text", ["/body/draft": ["name": "Order system", "job": "Check the return"]], true),
            ("a key the body doesn't have (the first key's name)", ["/body/key_name": "Ops"], false),
            ("another key the body doesn't have", ["/body/note": "x"], false),
            ("a key the draft doesn't have", ["/body/draft/auth": "none"], false),
            ("a key a field doesn't have", ["/body/draft/fields/0/required": true], false),
            ("a key the draft doesn't have, null", ["/body/draft/auth": NSNull()], false),
            ("a field that isn't an object", ["/body/draft/fields/1": 7], false),
            ("fields that aren't a list", ["/body/draft/fields": ["order": "string"]], false),
            ("a type that isn't one", ["/body/draft/fields/0/type": "date"], false),
            ("a field with no name", ["/body/draft/fields/0/name": ""], false),
            ("a max on an enum", ["/body/draft/fields/1/max": 3], false),
            ("a max of zero", ["/body/draft/fields/0/max": 0], false),
            ("a max that's text", ["/body/draft/fields/0/max": "40"], false),
            ("a max that isn't whole", ["/body/draft/fields/0/max": 40.5], false),
            ("values on a string", ["/body/draft/fields/0/values": ["a"]], false),
            ("an enum with null values", ["/body/draft/fields/1/values": NSNull()], false),
            ("an enum with no values", ["/body/draft/fields/1/values": [String]()], false),
            ("an enum's value that isn't text", ["/body/draft/fields/1/values/0": 1], false),
            ("an outcome that isn't text", ["/body/draft/outcomes/0": 3], false),
            ("outcomes that aren't a list", ["/body/draft/outcomes": "refunded"], false),
            ("text that isn't true or false", ["/body/draft/text": "no"], false),
            ("the body names another draft", ["/body/draft_id": "draft-other"], false),
            ("a blank name", ["/body/draft/name": " "], false),
            ("another kind of door", ["/body/kind": "email"], false),
        ]
        let shared = (try? Data(contentsOf: URL(fileURLWithPath: ".shared/vectors/door-draft-keys.json")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        var all: [Case] = cases
        if let shared, let list = shared["cases"] as? [[String: Any]] {
            all = list.compactMap { c in
                guard let name = c["name"] as? String, let set = c["set"] as? [String: Any], let ok = c["ok"] as? Bool else { return nil }
                return (name, set, ok)
            }
            try expectEqual(all.count, list.count)
            guard let keys = shared["keys"] as? [String: [String]], let types = shared["field_types"] as? [String] else {
                throw Failure(description: "the vector's keys")
            }
            try expectEqual(keys.mapValues { Set($0) }, DoorDraft.signedKeys)
            try expectEqual(Set(types), DoorDraft.fieldTypes)
        }
        for c in all {
            var doc: Any = answer
            for (pointer, value) in c.set {
                doc = doorSetting(doc, pointer.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)[...], value)
            }
            let offered = try DoorDraft.read(try JSONSerialization.data(withJSONObject: doc)) != nil
            try expect(offered == c.ok, "\(c.name): \(c.ok ? "offered" : "refused")")
        }
    },
    Test("the approval's answer reads as the door and its first key; a used draft is refused with tafs cloud's words", awaiting: {
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev1")
        let added = #"{"door":{"id":"api-7","app":"api","kind":"api","label":"ERP","open":true,"address":"/v1/doors/api/api-7/requests","proof":"proven","how":"by its key","keys":[],"today":0,"limit":100,"resting":false},"key":{"id":"k1","key":"tafs_api_x","last4":"k_x1","made_at":"2026-11-24T03:01:00Z"}}"#
        let transport = CannedTransport([(201, added), (410, #"{"error":"draft_used","words":"A door was already made from this draft."}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let act = KeyAct.addDraftedAPIDoor(taf: "taf-1", body: Data(#"{"kind":"api"}"#.utf8))
        let door = try await cloud.addDraftedDoor(act, assertion: "assert")
        try expectEqual(door.key.key, "tafs_api_x")
        try expectEqual(door.door.id, "api-7")
        try expectEqual(transport.sent[0].headers[Passkeys.headerName], "assert")
        try expectEqual(transport.sent[0].body, Data(#"{"kind":"api"}"#.utf8))
        do {
            _ = try await cloud.addDraftedDoor(act, assertion: "assert")
            throw Failure(description: "a used draft went through")
        } catch let refusal as CloudRefusal {
            try expectEqual(refusal.code, "draft_used")
            try expectEqual(refusal.words, "A door was already made from this draft.")
        }
    }),
]

/// Sets a JSON pointer's path (RFC 6901, unescaped) on a decoded JSON document, making objects as needed.
private func doorSetting(_ doc: Any, _ path: ArraySlice<String>, _ value: Any) -> Any {
    guard let key = path.first else { return value }
    if var list = doc as? [Any], let i = Int(key), i < list.count {
        list[i] = doorSetting(list[i], path.dropFirst(), value)
        return list
    }
    var object = doc as? [String: Any] ?? [:]
    object[key] = doorSetting(object[key] as Any, path.dropFirst(), value)
    return object
}
