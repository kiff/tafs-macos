import Foundation

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: nil)
private func english() throws -> Words { try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings")) }

private func begun(draft: String?, change: String = "") throws -> TafVersions.Begun {
    let d = draft.map { #""\#($0)""# } ?? "null"
    // The switch's whole answer, as tafs cloud sends it: `change` beside `switching`.
    return try TafVersions.begun(Data(#"{"switching":{"n":4,"draft":\#(d),"at":"2026-11-24T01:00:00Z"}\#(change)}"#.utf8))
}

private func draft(_ version: String, status: String = "draft") throws -> AccountClient.Draft {
    try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(#"{"id":"dr_1","agent_id":"a","status":"\#(status)","version":"\#(version)"}"#.utf8))
}

/// What one install did, in order.
private final class Steps {
    var did: [String] = []
}

private func use(_ steps: Steps, draft d: String?, shown: String?, read: AccountClient.Draft? = nil, change: String = "", tap: Error? = nil,
                 sign: Error? = nil, key: Error? = nil, live: Error? = nil, firstLive: Error? = nil) async throws -> VersionSwitch.Done {
    let words = try english()
    var firstLive = firstLive
    let b = try begun(draft: d, change: change)
    return await VersionSwitch.use(taf: "taf/1", n: 4, shownDraft: shown, words: words,
                                   begin: { steps.did.append("begin"); return b },
                                   readDraft: { steps.did.append("read \($0)"); return try read ?? draft("v7") },
                                   sign: { act in
                                       if case .installVersion(let taf, let n) = act { steps.did.append("sign \(taf) \(n)") }
                                       if let sign { throw sign }
                                       return "a1"
                                   },
                                   tapConfirm: { c in steps.did.append("tap \(c.kind)"); if let tap { throw tap } },
                                   confirm: { act in
                                       if case .confirmDraft(let id, let v) = act { steps.did.append("key \(id) \(v)") }
                                       if let key { throw key }
                                       return Data(#"{"status":"confirmed"}"#.utf8)
                                   },
                                   cancel: { steps.did.append("cancel") },
                                   makeLive: {
                                       steps.did.append($0.map { "live \($0)" } ?? "live")
                                       if let first = firstLive { firstLive = nil; throw first }
                                       if let live { throw live }
                                   })
}

private let tapWords = #","change":{"kind":"words","changed":["instructions"],"confirm":"tap"}"#

let tafVersionSwitchTests: [Test] = [
    Test("after any install the tafs are read again, not only after a version that brought a Card") {
        let src = try String(contentsOfFile: "Sources/App/taf/VersionInstall.swift", encoding: .utf8)
        guard let live = src.range(of: "case .live:"), let after = src.range(of: "await installedVersion?(taf, v.n)") else {
            throw Failure(description: "the install's live branch")
        }
        let between = String(src[live.upperBound..<after.lowerBound])
        try expect(between.contains("refreshTafs?()"), "the tafs are read again after the install")
        try expect(!between.contains("draft != nil"), "for every install, not only one with a Card")
    },
    Test("the switch's answer as tafs cloud sends it: change beside switching is read; one inside switching isn't", awaiting: {
        let beside = try TafVersions.begun(Data(#"{"switching":{"n":4,"draft":null,"at":"2026-11-24T01:00:00Z"},"change":{"kind":"words","changed":["instructions"],"confirm":"tap"},"stopped":[],"words":null}"#.utf8))
        try expectEqual(beside.switching.change?.installsOnTap, true)
        let inside = try TafVersions.begun(Data(#"{"switching":{"n":4,"draft":null,"at":"2026-11-24T01:00:00Z","change":{"kind":"words","confirm":"tap"}}}"#.utf8))
        try expectEqual(inside.switching.change, nil)  // not tafs cloud's shape: asks the key
        let odd = try TafVersions.begun(Data(#"{"switching":{"n":4,"draft":null,"at":"2026-11-24T01:00:00Z"},"change":7}"#.utf8))
        try expectEqual(odd.switching.change, nil)  // a change that doesn't read is as if absent
    }),
    Test("a version tafs cloud says a plain click installs (words or narrow, confirm tap): shown, then live unsigned, no key", awaiting: {
        for kind in ["words", "narrow"] {
            let steps = Steps()
            let done = try await use(steps, draft: nil, shown: nil, change: #","change":{"kind":"\#(kind)","changed":[],"confirm":"tap"}"#)
            guard case .live = done else { throw Failure(description: "\(kind): \(done)") }
            try expectEqual(steps.did, ["begin", "tap \(kind)", "live"])
        }
    }),
    Test("the click prompt closed cancels the switch and says nothing; nothing goes live", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: nil, shown: nil, change: tapWords, tap: CancellationError())
        try expectEqual(done, .closed)
        try expectEqual(steps.did, ["begin", "tap words", "cancel"])
    }),
    Test("a click install tafs cloud then wants signed (403 signature_required): the key signs and it's sent again signed, never unsigned", awaiting: {
        let wantsSigned = CloudRefusal(status: 403, body: Data(#"{"code":"signature_required","error":"Install it from your device: this version asks for your screen lock. Nothing was installed."}"#.utf8))
        let steps = Steps()
        let done = try await use(steps, draft: nil, shown: nil, change: tapWords, firstLive: wantsSigned)
        guard case .live = done else { throw Failure(description: "\(done)") }
        try expectEqual(steps.did, ["begin", "tap words", "live", "sign taf/1 4", "live a1"])
        // The key's sheet closed: the switch is cancelled, nothing is sent again.
        let closed = Steps()
        let backedOut = try await use(closed, draft: nil, shown: nil, change: tapWords, sign: CancellationError(), firstLive: wantsSigned)
        try expectEqual(backedOut, .closed)
        try expectEqual(closed.did, ["begin", "tap words", "live", "sign taf/1 4", "cancel"])
        // Refused again, signed: it says so, and nothing is sent a third time.
        let again = Steps()
        let refused = try await use(again, draft: nil, shown: nil, change: tapWords, live: wantsSigned)
        guard case .failed = refused else { throw Failure(description: "\(refused)") }
        try expectEqual(again.did, ["begin", "tap words", "live", "sign taf/1 4", "live a1"])
        // Any other refusal of the click install says why; the key isn't asked.
        let other = Steps()
        let no = try await use(other, draft: nil, shown: nil, change: tapWords, firstLive: CloudRefusal(status: 403, body: Data(#"{"code":"critical_key_required","error":"No."}"#.utf8)))
        guard case .failed = no else { throw Failure(description: "\(no)") }
        try expectEqual(other.did, ["begin", "tap words", "live"])
    }),
    Test("a tap on a change that widens, a confirm the Mac doesn't read, or no change at all: signed on the key as before", awaiting: {
        for change in [#","change":{"kind":"widen","confirm":"tap"}"#, #","change":{"kind":"words","confirm":"fingerprint"}"#,
                       #","change":{"kind":"words"}"#, #","change":"odd""#, ""] {
            let steps = Steps()
            _ = try await use(steps, draft: nil, shown: nil, change: change)
            try expectEqual(steps.did, ["begin", "sign taf/1 4", "live a1"])
        }
    }),
    Test("a Card to confirm comes first, whatever the change says: the key confirms it and no click prompt shows", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: "dr_1", shown: "v7", change: #","change":{"kind":"narrow","confirm":"tap"}"#)
        guard case .live = done else { throw Failure(description: "\(done)") }
        try expectEqual(steps.did, ["begin", "read dr_1", "key dr_1 v7", "live"])
    }),
    Test("a version with a Card: KIFF's draft read here, the key confirms the version shown, then tafs cloud makes it live", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: "dr_1", shown: "v7")
        guard case .live = done else { throw Failure(description: "\(done)") }
        try expectEqual(steps.did, ["begin", "read dr_1", "key dr_1 v7", "live"])
    }),
    Test("a version with no Card: the key signs its …/live, which goes with that assertion", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: nil, shown: nil)
        guard case .live = done else { throw Failure(description: "\(done)") }
        try expectEqual(steps.did, ["begin", "sign taf/1 4", "live a1"])
    }),
    Test("a Card KIFF already took isn't confirmed again, and the key still signs the install before it goes live", awaiting: {
        for status in ["confirmed", "claimed"] {
            let steps = Steps()
            let done = try await use(steps, draft: "dr_1", shown: "v7", read: try draft("v7", status: status))
            guard case .live = done else { throw Failure(description: "\(done)") }
            try expectEqual(steps.did, ["begin", "read dr_1", "sign taf/1 4", "live a1"])
        }
    }),
    Test("a Card the key just confirmed is the yes: …/live goes without a signature of its own", awaiting: {
        let steps = Steps()
        _ = try await use(steps, draft: "dr_1", shown: "v7")
        try expectEqual(steps.did.last, "live")
    }),
    Test("a Card no one was shown is read first, and nothing is signed or sent", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: "dr_1", shown: nil)
        try expectEqual(done, .read)
        try expectEqual(steps.did, ["begin"])
    }),
    Test("a Card that changed since it was shown is never confirmed: the switch is cancelled and it's shown again", awaiting: {
        let steps = Steps()
        let done = try await use(steps, draft: "dr_1", shown: "v6")
        try expectEqual(done, .changed(try draft("v7")))
        try expectEqual(steps.did, ["begin", "read dr_1", "cancel"])
    }),
    Test("the key's sheet closed, for a Card or for the install, cancels the switch and says nothing; nothing goes live", awaiting: {
        let keyClosed = Steps()
        let r1 = try await use(keyClosed, draft: "dr_1", shown: "v7", key: CancellationError())
        try expectEqual(r1, .closed)
        try expectEqual(keyClosed.did, ["begin", "read dr_1", "key dr_1 v7", "cancel"])
        let signClosed = Steps()
        let r2 = try await use(signClosed, draft: nil, shown: nil, sign: CancellationError())
        try expectEqual(r2, .closed)
        try expectEqual(signClosed.did, ["begin", "sign taf/1 4", "cancel"])
        let signFailed = Steps()
        let r3 = try await use(signFailed, draft: nil, shown: nil, sign: KIFFError.unreadable)
        try expectEqual(r3, .failed(try english()("common.not_sent_unconfirmed")))
        try expectEqual(signFailed.did, ["begin", "sign taf/1 4", "cancel"])
        let elsewhere = Steps()
        let r5 = try await use(elsewhere, draft: nil, shown: nil, sign: ApproveOnPhone())
        try expectEqual(r5, .failed(try english()("approval.device_can_not_approve_approve")))
    }),
    Test("KIFF's card_revised offers Draft its Card again; another refusal leaves the switch to finish or cancel", awaiting: {
        let words = try english()
        let stale = Steps()
        let r4 = try await use(stale, draft: "dr_1", shown: "v7", key: KIFFError.refused(status: 409, code: "card_revised"))
        try expectEqual(r4, .stale(words("version.card_out_of_date", ["n": "4"])))
        try expectEqual(stale.did, ["begin", "read dr_1", "key dr_1 v7"])
        let other = Steps()
        let failed = try await use(other, draft: "dr_1", shown: "v7", key: KIFFError.refused(status: 503, code: "down"))
        guard case .failed(let line) = failed, line.hasPrefix("Installing version 4 didn't finish") else { throw Failure(description: "\(failed)") }
        try expectEqual(other.did, ["begin", "read dr_1", "key dr_1 v7"])
        let phone = Steps()
        let r5 = try await use(phone, draft: "dr_1", shown: "v7", key: ApproveOnPhone())
        try expectEqual(r5, .failed(words("approval.device_can_not_approve_approve")))
    }),
    Test("tafs cloud refusing to make it live says so, as not live without a Card and unfinished with one", awaiting: {
        let words = try english()
        let refusal = CloudRefusal(status: 409, body: Data(#"{"error":"card not confirmed"}"#.utf8))
        let bare = try await use(Steps(), draft: nil, shown: nil, live: refusal)
        try expectEqual(bare, .failed(words("version.not_live", ["n": "4", "why": "card not confirmed"])))
        let carded = try await use(Steps(), draft: "dr_1", shown: "v7", live: refusal)
        try expectEqual(carded, .failed(words("version.install_unfinished", ["n": "4", "why": "card not confirmed"])))
    }),
    Test("beginning: a run in the way says tafs cloud's words and is offered Stop it and install; another refusal can't go live", awaiting: {
        let words = try english()
        let blocked = await VersionSwitch.prepare(n: 4, words: words, begin: {
            throw CloudRefusal(status: 409, body: Data(#"{"error":"blocked","words":"A run waits on you.","blocking":[{"run":"r1"}]}"#.utf8))
        })
        try expectEqual(blocked, .blocked("A run waits on you."))
        let plain = await VersionSwitch.prepare(n: 4, words: words, begin: {
            throw CloudRefusal(status: 409, body: Data(#"{"error":"switching"}"#.utf8))
        })
        try expectEqual(plain, .failed(words("version.cant_go_live", ["n": "4", "why": "switching"])))
    }),
    Test("a signed install: …/live with the key's assertion over the exact request (KeyAct.installVersion), empty body", awaiting: {
        let transport = CannedTransport([(200, #"{"live":4}"#)])
        try await CloudClient(transport: transport, session: session).makeLive(of: "taf/1", version: 4, assertion: "a1")
        let act = KeyAct.installVersion(taf: "taf/1", n: 4)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, [act.method + " " + act.path])
        try expectEqual(act.path, "/v1/tafs/taf%2F1/versions/4/live")
        try expectEqual(transport.sent[0].headers[Passkeys.headerName], "a1")
        try expectEqual(transport.sent[0].body, act.body)
        try expectEqual(act.body, Data())
    }),
    Test("tafs cloud's switch routes: begin with redraft and stop_blocking, its stopped words, and make live; none signed", awaiting: {
        let transport = CannedTransport([
            (200, #"{"switching":{"n":4,"draft":"dr_1","at":"2026-11-24T01:00:00Z"},"stopped":[{"run":"r1"}],"words":"Stopped 1 run."}"#),
            (200, #"{"switching":{"n":4,"draft":null,"at":"2026-11-24T01:00:00Z"},"stopped":[],"words":"Nothing stopped."}"#),
            (200, #"{"live":4}"#),
        ])
        let cloud = CloudClient(transport: transport, session: session)
        let first = try await cloud.beginSwitch(of: "taf/1", version: 4, redraft: true, stopBlocking: true)
        try expectEqual(first.switching.draft, "dr_1")
        try expectEqual(first.stoppedWords, "Stopped 1 run.")
        let second = try await cloud.beginSwitch(of: "taf/1", version: 4)
        try expectEqual(second.stoppedWords, nil)
        try await cloud.makeLive(of: "taf/1", version: 4)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path },
                        ["POST /v1/tafs/taf%2F1/versions/4/switch", "POST /v1/tafs/taf%2F1/versions/4/switch", "POST /v1/tafs/taf%2F1/versions/4/live"])
        try expectEqual(String(decoding: transport.sent[0].body, as: UTF8.self), #"{"redraft":true,"stop_blocking":true}"#)
        try expectEqual(String(decoding: transport.sent[1].body, as: UTF8.self), #"{"redraft":false,"stop_blocking":false}"#)
        try expectEqual(transport.sent.contains { $0.headers.keys.contains { $0.hasPrefix("KIFF-") } }, false)
    }),
    Test("a draft's Cards as the owner reads them: new ones as one, a revised one now and after, an unchanged one once, removed ones") {
        let words = try english()
        let json = #"""
        {"id":"dr_1","agent_id":"a","status":"draft","version":"v7",
         "cards":[{"lines":["Refund a payment: up to €100.00 each"]},
                  {"lines":["Refund a payment: up to €100.00 each"]},
                  {"lines":["Send an email"],"current":{"lines":["Read email"]}},
                  {"lines":["20 calls a day"]},
                  {"lines":["Read files"],"current":{"lines":["Read files"]},"unchanged":true}],
         "retires":[{"id":"c9","current":{"lines":["Delete files"]}}]}
        """#
        let d = try AccountClient.decoder.decode(AccountClient.Draft.self, from: Data(json.utf8))
        try expectEqual(d.shown(words), [
            .new(lines: ["Refund a payment: up to €100.00 each", "20 calls a day"]),
            .one(now: ["Read email"], after: ["Send an email"], unchanged: false),
            .one(now: ["Read files"], after: ["Read files"], unchanged: true),
        ])
        try expectEqual(d.retires?.first.flatMap { $0.current }.map { AccountClient.Draft.lines(of: $0, words) }, ["Delete files"])
    },
]
