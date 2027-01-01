import Foundation

// The shared first screens (kiff/tafs contracts/flows/welcome.json, at the pin), each case run through this Mac's own
// `FirstScreens`: the read after a sign-in, leaving the first pages, the page about the fingerprint, and the first Card's.

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

/// tafs cloud never reached: what the transport throws when this Mac is offline.
private struct Offline: Transport {
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) { throw URLError(.notConnectedToInternet) }
}

/// tafs cloud answering only after `delay`, for a read that's late.
private struct Slow: Transport {
    let delay: TimeInterval
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        try await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
        return (200, Data(#"{"welcome":{"show":true}}"#.utf8))
    }
}

private func flow() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/flows/welcome.json"))
    return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
}

/// A case's answer as this Mac would meet it: a status and body, "offline" or "late".
private func answer(_ given: Any?, id: String) throws -> FirstScreens.Answer {
    if let word = given as? String {
        if word == "offline" { return .offline }
        if word == "late" { return .late }
        throw Failure(description: "\(id): answer \(word)")
    }
    guard let a = given as? [String: Any], let status = a["status"] as? Int, let body = a["body"] else {
        throw Failure(description: "\(id): answer \(String(describing: given))")
    }
    return .answered(status: status, body: try JSONSerialization.data(withJSONObject: body))
}

/// A cloud client whose transport answers the case: offline, or one canned status and body.
private func cloud(_ given: Any?, id: String) throws -> (CloudClient, CannedTransport?) {
    switch try answer(given, id: id) {
    case .offline, .late: return (CloudClient(transport: Offline(), session: session), nil)
    case .answered(let status, let body):
        let canned = CannedTransport([(status, String(decoding: body, as: UTF8.self))])
        return (CloudClient(transport: canned, session: session), canned)
    }
}

private func to(_ value: Any?, id: String) throws -> FirstScreens.To {
    switch value as? String {
    case "coach": return .coach
    case "approve": return .approve
    case "back": return .back
    case let page?: return .page(page)
    case nil: throw Failure(description: "\(id): to \(String(describing: value))")
    }
}

private func button(_ value: Any?, id: String) throws -> FirstScreens.Page.Action? {
    guard let b = value as? [String: Any] else { return nil }
    try expect(Set(b.keys).isSubset(of: ["words", "to", "read"]), "\(id): a button's parts \(b.keys.sorted())")
    return .init(words: b["words"] as? String, to: try to(b["to"], id: id), read: try b["read"].map { try to($0, id: id) })
}

/// The shared file's page, in this Mac's shape, so the two compare whole.
private func page(_ p: [String: Any]) throws -> FirstScreens.Page {
    let id = p["id"] as? String ?? "?"
    try expect(Set(p.keys).isSubset(of: ["id", "when", "picture", "title", "body", "chat", "back", "leave", "go", "other", "on"]),
               "\(id): a page's parts \(p.keys.sorted())")
    guard let when = FirstScreens.Page.When(rawValue: p["when"] as? String ?? ""), let leave = try button(p["leave"], id: id),
          let go = try button(p["go"], id: id) else { throw Failure(description: "\(id): when, leave or go") }
    var on: [String: FirstScreens.Page.DeviceWords] = [:]
    for (device, w) in p["on"] as? [String: [String: Any]] ?? [:] {
        let note = w["note"] as? [String: String] ?? [:]
        on[device] = .init(title: w["title"] as? String ?? "", body: w["body"] as? [String] ?? [],
                           noteTitle: note["title"] ?? "", noteBody: note["body"] ?? "")
    }
    let chat = (p["chat"] as? [[String: String]] ?? []).map { (from: $0["from"] ?? "", words: $0["words"] ?? "") }
    return FirstScreens.Page(id: id, when: when, picture: p["picture"] as? String ?? "", title: p["title"] as? String,
                             body: p["body"] as? [String] ?? [], chat: chat, back: p["back"] as? String, leave: leave, go: go,
                             other: try button(p["other"], id: id), on: on)
}

/// Every key a page draws, from the English catalogs at the pin.
private func catalogKeys() throws -> Set<String> {
    var keys = Set<String>()
    for name in ["welcome", "onboarding", "common"] {
        let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/app/strings/en/\(name).json"))
        keys.formUnion((try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]).keys)
    }
    return keys
}

let pairingFirstScreensTests: [Test] = [
    Test("contracts/flows/welcome.json: the file holds only the parts this Mac reads, so a new rule is read before it's passed") {
        let f = try flow()
        try expectEqual(Set(f.keys), Set(["flow", "about", "rule", "pages", "decided_within_ms", "reads", "lets_go", "starts", "yes",
                                          "first_card", "open"]))
        try expectEqual(f["decided_within_ms"] as? Int, Int(FirstScreens.decidedWithin * 1000))
        try expectEqual((f["open"] as? [Any])?.count, 0)
    },

    Test("contracts/flows/welcome.json reads: the first pages show only for a 200 with welcome.show exactly true, for the session still signed in") {
        let cases = try flow()["reads"] as? [[String: Any]] ?? []
        try expect(cases.count >= 11, "the read's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let given = c["given"] as? [String: Any] ?? [:]
            try expect(Set(given.keys).isSubset(of: ["answer", "same_session"]), "\(id): given \(given.keys.sorted())")
            let next = FirstScreens.next(try answer(given["answer"], id: id), sameSession: given["same_session"] as? Bool ?? false)
            try expect(next.rawValue == (c["expect"] as? [String: Any])?["next"] as? String, "\(id): \(next)")
        }
    },

    Test("contracts/flows/welcome.json starts: the read is decided before the account's own load, with no wait on it", awaiting: {
        let cases = try flow()["starts"] as? [[String: Any]] ?? []
        try expect(!cases.isEmpty, "the start's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let given = c["given"] as? [String: Any] ?? [:]
            try expect(Set(given.keys).isSubset(of: ["account_load", "answer", "same_session"]), "\(id): given \(given.keys.sorted())")
            let (client, _) = try cloud(given["answer"], id: id)
            // The read is asked alone: nothing of the account's load is waited on, held or not.
            let read = await FirstScreens.read(client)
            let next = FirstScreens.next(read, sameSession: given["same_session"] as? Bool ?? false)
            try expect(next.rawValue == (c["expect"] as? [String: Any])?["next"] as? String, "\(id): \(next)")
        }
    }),

    Test("the read: an answer later than the wait is late, and opens the app with none", awaiting: {
        let client = CloudClient(transport: Slow(delay: 0.5), session: session)
        let read = await FirstScreens.read(client, within: 0.05)
        try expect(read == .late, "\(read)")
        try expect(FirstScreens.next(read, sameSession: true) == .app, "late opens the app")
        let inTime = await FirstScreens.read(CloudClient(transport: Slow(delay: 0.01), session: session), within: 1)
        try expect(FirstScreens.next(inTime, sameSession: true) == .celebrate, "\(inTime)")
    }),

    Test("contracts/flows/welcome.json lets_go: leaving sends POST /v1/me/welcome with {} and closes, whatever tafs cloud answers", awaiting: {
        let cases = try flow()["lets_go"] as? [[String: Any]] ?? []
        try expect(cases.count >= 3, "leaving's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let expected = c["expect"] as? [String: Any] ?? [:]
            let sends = expected["sends"] as? [String: Any] ?? [:]
            let (client, canned) = try cloud((c["given"] as? [String: Any])?["answer"], id: id)
            // `leave` returns whatever happens: the sheet closes on its return.
            await FirstScreens.leave(client)
            try expect(expected["sheet_closes"] as? Bool == true, "\(id): closes")
            if let canned {
                try expectEqual(canned.sent.map(\.method), [sends["method"] as? String ?? "?"])
                try expectEqual(canned.sent.map(\.path), [sends["path"] as? String ?? "?"])
                try expectEqual(try canned.sent.map { try JSONSerialization.jsonObject(with: $0.body) as? NSDictionary },
                                [sends["body"] as? NSDictionary])
            }
        }
    }),

    Test("contracts/flows/welcome.json yes: the page about the fingerprint shows unless tafs cloud says whole it's read; only its button sends", awaiting: {
        let cases = try flow()["yes"] as? [[String: Any]] ?? []
        try expect(cases.count >= 9, "the page's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let given = c["given"] as? [String: Any] ?? [:]
            let expected = c["expect"] as? [String: Any] ?? [:]
            if let tapped = given["tapped"] as? String {
                guard let tap = ["go": FirstScreens.Tap.go, "leave": .leave, "why": .why][tapped] else {
                    throw Failure(description: "\(id): tapped \(tapped)")
                }
                let canned = CannedTransport([(200, "{}")])
                let goesOn = await FirstScreens.tapped(tap, CloudClient(transport: canned, session: session))
                try expect(goesOn == expected["goes_on"] as? Bool, "\(id): goes on \(goesOn)")
                if let sends = expected["sends"] as? [String: Any] {
                    try expectEqual(canned.sent.map(\.method), [sends["method"] as? String ?? "?"])
                    try expectEqual(canned.sent.map(\.path), [sends["path"] as? String ?? "?"])
                    try expectEqual(try canned.sent.map { try JSONSerialization.jsonObject(with: $0.body) as? NSDictionary },
                                    [sends["body"] as? NSDictionary])
                } else {
                    try expect(canned.sent.isEmpty, "\(id): sent nothing")
                }
            } else {
                try expect(Set(given.keys) == ["answer"], "\(id): given \(given.keys.sorted())")
                let shows = FirstScreens.yesShows(try answer(given["answer"], id: id))
                try expect(shows == expected["shows"] as? Bool, "\(id): shows \(shows)")
            }
        }
    }),

    Test("contracts/flows/welcome.json first_card: a first taf's Card gets its page, which leads to the fingerprint's page until it's read") {
        let cases = try flow()["first_card"] as? [[String: Any]] ?? []
        try expect(cases.count >= 4, "the first Card's cases")
        for c in cases {
            let id = c["id"] as? String ?? "?"
            let given = c["given"] as? [String: Any] ?? [:]
            let expected = c["expect"] as? [String: Any] ?? [:]
            let shown = FirstScreens.firstCard(tafsApproved: given["tafs_approved"] as? Int ?? -1, yesRead: given["yes_read"] as? Bool ?? false,
                                               noCard: given["no_card"] as? Bool ?? false)
            try expect((shown != nil) == expected["shows"] as? Bool, "\(id): shows \(String(describing: shown))")
            if let goes = expected["goes_to"] as? String {
                // No page goes on to what they were approving, as before.
                try expect((shown ?? .approve) == (try to(goes, id: id)), "\(id): goes to \(String(describing: shown))")
            }
        }
    },

    Test("the first Card's page is tafs cloud's word where it gives one, whatever this Mac's list counts, and the list's only where it gives none") {
        func answer(_ body: String, status: Int = 200) -> FirstScreens.Answer { .answered(status: status, body: Data(body.utf8)) }
        try expectEqual(FirstScreens.firstCardShows(answer(#"{"welcome":{"show":false},"first_card":{"show":true}}"#)), true)
        try expectEqual(FirstScreens.firstCardShows(answer(#"{"first_card":{"show":false,"approved_at":"2026-12-30T12:00:00.000Z"}}"#)), false)
        try expectEqual(FirstScreens.firstCardShows(answer(#"{"welcome":{"show":true}}"#)), nil)
        try expectEqual(FirstScreens.firstCardShows(answer(#"{"first_card":{"show":"yes"}}"#)), nil)
        try expectEqual(FirstScreens.firstCardShows(answer(#"{"first_card":{"show":true}}"#, status: 503)), nil)
        try expectEqual(FirstScreens.firstCardShows(.offline), nil)
        // Approved on another device, none on this Mac's list: no page. None approved anywhere, though this list counts one
        // (a taf approved here that tafs cloud never heard of): the page. No word: this list decides.
        try expectEqual(FirstScreens.firstCard(tafsApproved: FirstScreens.tafsApproved(said: false, listed: 0), yesRead: true), nil)
        try expectEqual(FirstScreens.firstCard(tafsApproved: FirstScreens.tafsApproved(said: true, listed: 2), yesRead: true), .approve)
        try expectEqual(FirstScreens.firstCard(tafsApproved: FirstScreens.tafsApproved(said: nil, listed: 0), yesRead: false), .page("yes"))
        try expectEqual(FirstScreens.firstCard(tafsApproved: FirstScreens.tafsApproved(said: nil, listed: 1), yesRead: false), nil)
    },

    Test("contracts/flows/welcome.json pages: this Mac's pages are the shared file's, in its order, and each key is in the words") {
        let pages = try flow()["pages"] as? [String: Any] ?? [:]
        let order = try (pages["order"] as? [[String: Any]] ?? []).map(page)
        try expectEqual(FirstScreens.pages.map(\.id), order.map(\.id))
        for (mine, shared) in zip(FirstScreens.pages, order) { try expect(mine == shared, "\(mine.id) differs from the shared page") }
        try expectEqual((pages["why"] as? [String: Any])?["words"] as? String, FirstScreens.why)
        let keys = try catalogKeys()
        for p in FirstScreens.pages {
            let drawn = [p.title].compactMap { $0 } + p.body + p.chat.map(\.words) + [p.leave.words, p.go.words, p.other?.words].compactMap { $0 }
                + p.on.values.flatMap { [$0.title, $0.noteTitle, $0.noteBody] + $0.body }
            for k in drawn { try expect(keys.contains(k), "\(p.id): \(k) isn't in the words") }
        }
        try expect(keys.contains(FirstScreens.why), "why")
    },
]
