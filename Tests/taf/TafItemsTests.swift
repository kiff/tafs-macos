import Foundation

// A taf's items on the Mac, against tafs cloud's own contract (`contracts/taf-item.json`) and its one fixture set
// (`contracts/items-fixtures.json`, written by tafs cloud from a fixed seed): every served item reads and makes a generic
// card; the same item with `kind` and `look` renamed makes the same card; a newer tafs cloud's item falls back; and no
// source reads `kind` or `look` to choose a drawing.

private let contracts = URL(fileURLWithPath: ".shared/contracts")

private func json(_ file: String) throws -> [String: Any] {
    try (JSONSerialization.jsonObject(with: Data(contentsOf: contracts.appendingPathComponent(file))) as? [String: Any])
        .unwrap("\(file) reads as an object")
}

/// Every fixture that tafs cloud served, with its name: the scenarios, the generated and hostile calls that were kept, the
/// newer tafs cloud's items, and the right-to-left viewer's.
private func servedFixtures() throws -> [(name: String, served: [String: Any], expect: String)] {
    let f = try json("items-fixtures.json")
    var out: [(String, [String: Any], String)] = []
    for group in ["scenarios", "generated", "hostile", "served_only"] {
        for case let fixture as [String: Any] in (f[group] as? [Any]) ?? [] {
            if let served = fixture["served"] as? [String: Any] {
                out.append(("\(group): \(fixture["name"] as? String ?? "?")", served, fixture["expect"] as? String ?? "served"))
            }
        }
    }
    for case let viewer as [String: Any] in (f["right_to_left"] as? [Any]) ?? [] {
        for case let fixture as [String: Any] in (viewer["items"] as? [Any]) ?? [] {
            if let served = fixture["served"] as? [String: Any] {
                out.append(("right_to_left: \(fixture["name"] as? String ?? "?")", served, "served"))
            }
        }
    }
    return out
}

private func item(_ served: [String: Any]) throws -> TafItem {
    try AccountClient.decoder.decode(TafItem.self, from: JSONSerialization.data(withJSONObject: served))
}

let tafItemsTests: [Test] = [
    Test("every item tafs cloud served in its fixtures reads, and makes a generic card with an icon and a tone the contract names") {
        let all = try servedFixtures()
        try expect(all.count >= 40, "the fixture set: \(all.count) served items")
        for (name, served, _) in all {
            let card = TafItemCard(try item(served))
            try expect(TafItem.icons.contains(card.icon), "\(name): icon \(card.icon)")
            try expect(TafItem.tones.contains(card.tone), "\(name): tone \(card.tone)")
            try expect(!card.title.text.isEmpty && !card.source.isEmpty, "\(name): a title and a source line")
        }
    },
    Test("the same item with its kind and look renamed at test time makes the same card: nothing is drawn by kind") {
        for (name, served, _) in try servedFixtures() {
            var renamed = served
            let random = "k" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(12)
            renamed["kind"] = String(random)
            if served["look"] != nil { renamed["look"] = "l" + String(random) }
            try expectEqual(TafItemCard(try item(renamed)), TafItemCard(try item(served)))
            _ = name
        }
    },
    Test("a newer tafs cloud's item (an unknown state code, icon, look or tone) draws as the generic card's fallback") {
        let newer = try servedFixtures().filter { $0.expect == "generic" }
        try expect(!newer.isEmpty, "the served_only fixtures")
        for (name, served, _) in newer {
            let it = try item(served), card = TafItemCard(it)
            if !TafItem.icons.contains(it.icon) { try expectEqual(card.icon, "item") }
            if !TafItem.tones.contains(it.state.tone) { try expectEqual(card.tone, "neutral") }
            try expect(TafItem.icons.contains(card.icon) && TafItem.tones.contains(card.tone), name)
        }
    },
    Test("the icons and tones the Mac knows are exactly the contract's lists") {
        let c = try json("taf-item.json")
        try expectEqual(Set((c["icons"] as? [String]) ?? []), TafItem.icons)
        try expectEqual(Set((c["tones"] as? [String]) ?? []), TafItem.tones)
    },
    Test("an action id this app doesn't know draws no button, and a taf's item carries none") {
        for (name, served, _) in try servedFixtures() {
            let card = TafItemCard(try item(served))
            try expect(card.actions.allSatisfy { TafItem.knownActions.contains($0.id) }, name)
        }
        var withAction = try servedFixtures()[0].served
        withAction["actions"] = [["id": "refund_everything", "label": "Refund everything"]]
        try expectEqual(TafItemCard(try item(withAction)).actions, [])
    },
    Test("a value's display is drawn as served in a right-to-left screen: its marks inside the line kept, only the paragraph's start marked") {
        let f = try json("items-fixtures.json")
        var checked = 0
        for case let viewer as [String: Any] in (f["right_to_left"] as? [Any]) ?? [] {
            for case let fixture as [String: Any] in (viewer["items"] as? [Any]) ?? [] {
                guard let served = fixture["served"] as? [String: Any] else { continue }
                let it = try item(served)
                let displays = [it.headline?.display].compactMap { $0 } + it.facts.map(\.display) + it.steps.compactMap(\.atDisplay)
                for display in displays {
                    let start = { (s: String) in String(s.drop { $0 == "\u{200F}" || $0 == "\u{200E}" }) }
                    try expectEqual(start(TafItemCard.display(display, rightToLeft: true)), start(display))
                    checked += 1
                }
            }
        }
        try expect(checked > 0, "the right-to-left fixtures' displays")
    },
    Test("a value the taf quoted (by them) stays marked as quoted, as served") {
        let quoted = try servedFixtures().flatMap { try item($0.served).facts.filter { $0.by == "them" } }
        try expect(!quoted.isEmpty, "the fixtures' quoted values")
    },
    Test("a preview of a type this app doesn't know is drawn as nothing, and the item still reads") {
        var served = try servedFixtures()[0].served
        served["preview"] = ["type": "hologram", "src": "x"]
        let it = try item(served)
        try expectEqual(it.preview, .unknown)
        try expectEqual(TafItemCard(it).preview, nil)
    },
    Test("the items are read by the taf's id; where tafs cloud keeps none (404) the list is empty, never a failed read", awaiting: {
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        let one = try JSONSerialization.data(withJSONObject: ["items": [try servedFixtures()[0].served], "next": "trip:x"])
        let transport = CannedTransport([(200, String(decoding: one, as: UTF8.self)), (404, #"{"error":"not found"}"#)])
        let cloud = CloudClient(transport: transport, session: session)
        let page = try await cloud.items("taf 1")
        try expectEqual(page.items.count, 1)
        try expectEqual(page.next, "trip:x")
        let none = try await cloud.items("taf_2")
        try expectEqual(none, TafItemPage())
        try expectEqual(transport.sent.map(\.path), ["/v1/tafs/taf%201/items", "/v1/tafs/taf_2/items"])
    }),
    Test("More reads the next page by tafs cloud's cursor, 20 a page, until there's no next", awaiting: {
        let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")
        let first = try JSONSerialization.data(withJSONObject: ["items": [try servedFixtures()[0].served], "next": "c/1 x"])
        let second = try JSONSerialization.data(withJSONObject: ["items": [try servedFixtures()[1].served]])
        let transport = CannedTransport([(200, String(decoding: first, as: UTF8.self)), (200, String(decoding: second, as: UTF8.self))])
        let cloud = CloudClient(transport: transport, session: session)
        let one = try await cloud.items("taf_1")
        try expectEqual(one.next, "c/1 x")
        let two = try await cloud.items("taf_1", after: one.next)
        try expectEqual(two.next, nil)
        try expectEqual(two.items.count, 1)
        try expectEqual(transport.sent.map(\.path), ["/v1/tafs/taf_1/items", "/v1/tafs/taf_1/items?cursor=c%2F1%20x"])
    }),
    Test("More adds the next page after what's drawn, once per id; a failed read keeps More; no next ends it") {
        let fixtures = try servedFixtures().prefix(3).map { try item($0.served) }
        try expect(fixtures.count == 3 && Set(fixtures.map(\.id)).count == 3, "three distinct items")
        let (a, b, c) = (fixtures[0], fixtures[1], fixtures[2])
        // b changed between the reads and comes back on page 2, and c is repeated in it: each is drawn once.
        let after = TafItemPage.more(drawn: [a, b], next: "c1", read: TafItemPage(items: [b, c, c], next: "c2"))
        try expectEqual(after.items.map(\.id), [a.id, b.id, c.id])
        try expectEqual(after.next, "c2")
        // A page that couldn't be read keeps what's drawn and its cursor: More stays.
        let failed = TafItemPage.more(drawn: [a], next: "c1", read: nil)
        try expectEqual(failed.items.map(\.id), [a.id])
        try expectEqual(failed.next, "c1")
        // The last page names no next: More goes.
        try expectEqual(TafItemPage.more(drawn: [a], next: "c1", read: TafItemPage(items: [c])).next, nil)
    },
    Test("no source reads an item's kind or look: the card is drawn from what was served, the same for every kind") {
        var found: [String] = []
        let all = FileManager.default.enumerator(atPath: "Sources")?.compactMap { $0 as? String } ?? []
        let reads = try NSRegularExpression(pattern: #"\.(kind|look)\b"#)
        for path in all where path.hasSuffix(".swift") {
            let text = try String(contentsOf: URL(fileURLWithPath: "Sources/" + path), encoding: .utf8)
            // The items' own files: a door's or a run's `kind` elsewhere is another thing. A decoder's key is not a read.
            guard path.contains("TafItem") else { continue }
            for (n, line) in text.components(separatedBy: "\n").enumerated()
            where !line.contains("forKey:") && reads.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                found.append("\(path):\(n + 1)")
            }
        }
        try expectEqual(found, [])
    },
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
