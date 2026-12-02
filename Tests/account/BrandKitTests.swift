import Foundation

/// Account › Brand's read: tafs cloud's `GET /v1/brand`, as its own contract
/// pins it (kiff/tafs `contracts/brand-kit.json`, written by tafs cloud's tests), read with no rule of the app's own.
private func contractAnswer() throws -> Data {
    let file = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit.json"))) as? [String: Any]
    guard let answer = file?["answer"] else { throw Failure(description: "no answer in the brand kit contract") }
    return try JSONSerialization.data(withJSONObject: answer)
}

private let brandSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

let accountBrandKitTests: [Test] = [
    Test("a kit this Mac can't decode (a later shape, its links as named slots) is unread, never the page; no kit is none") {
        let file = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit.json"))) as? [String: Any]
        guard var answer = file?["answer"] as? [String: Any], var kit = answer["kit"] as? [String: Any] else {
            throw Failure(description: "no kit in the brand kit contract")
        }
        kit["links"] = ["website": "https://acme.example", "other": ["label": "Status", "url": "https://acme.example/status"]]
        kit["shape"] = 2
        answer["kit"] = kit
        let reshaped = try BrandKit.read(try JSONSerialization.data(withJSONObject: answer), sha256: { _ in Data(count: 32) })
        try expectEqual(reshaped.kit, nil)
        try expectEqual(reshaped.kitUnread, true)
        try expectEqual(reshaped.words.title, "Brand")
        try expect(reshaped.words.unread != nil, "tafs cloud's unread line is there to say")
        answer["kit"] = NSNull()
        let none = try BrandKit.read(try JSONSerialization.data(withJSONObject: answer), sha256: { _ in Data(count: 32) })
        try expectEqual(none.kit, nil)
        try expectEqual(none.kitUnread, false)
        answer["kit"] = nil
        let absent = try BrandKit.read(try JSONSerialization.data(withJSONObject: answer), sha256: { _ in Data(count: 32) })
        try expectEqual(absent.kitUnread, false)
    },
    Test("the brand kit reads as tafs cloud's contract pins it: the signed kit, its own hosts, the limits as data and every word") {
        let read = try AccountClient.decoder.decode(BrandKit.self, from: try contractAnswer())
        guard let kit = read.kit else { throw Failure(description: "no signed kit read") }
        try expectEqual(kit.version, 1)
        try expectEqual(kit.name, "Acme support")
        try expectEqual(kit.company.legalName, "Acme Ltd")
        try expectEqual(kit.footer["fr"], "Répondez à cet e-mail pour nous écrire.")
        try expectEqual(kit.colours.accent, "#ff9a1a")
        try expectEqual(kit.links.map(\.host), ["acme.example", "play.google.com"])
        try expect(kit.links.allSatisfy(\.hostMatches), "tafs cloud's hosts are the signed URLs'")
        try expectEqual(kit.logo, nil)
        try expectEqual(kit.kitSHA256.count, 64)
        try expectEqual(read.ownHosts, ["acme.example"])
        try expectEqual(read.limits.linksMax, 4)
        try expectEqual(read.limits.logo.types, ["image/png", "image/jpeg"])
        try expectEqual(read.limits.logo.maxBytes, 1_048_576)
        try expect(read.limits.languages.contains("pt-BR"), "the footer's languages are tafs cloud's list")
        try expectEqual(read.words.title, "Brand")
        try expectEqual(read.words.fields["legal_name"], "Company name")
        try expect(!(read.words.help["sign"] ?? "").isEmpty, "what signing does, in tafs cloud's words")
        // The screen's buttons and the sign sheet's lines are tafs cloud's too (tafs#2541): none of them is the app's.
        try expectEqual(read.words.actions["check"], "Check and sign")
        try expectEqual(read.words.actions["edit"], "Change the brand kit")
        try expectEqual(read.words.signHeading, "What you sign")
        try expect(read.words.signHosts != nil && read.words.signFooters != nil, "the sign sheet's lines")
        try expect((read.words.unread ?? "").contains("last one you signed"), "the unread line says mail keeps the last signed kit")
    },
    Test("no signed kit yet reads as none, with tafs cloud's words for it; a logo reads by its hash and the path it's served at") {
        var answer = try JSONSerialization.jsonObject(with: try contractAnswer()) as? [String: Any] ?? [:]
        answer["kit"] = NSNull()
        let none = try AccountClient.decoder.decode(BrandKit.self, from: try JSONSerialization.data(withJSONObject: answer))
        try expectEqual(none.kit, nil)
        try expect(!none.words.none.isEmpty, "the empty screen's line is tafs cloud's")
        var withLogo = try JSONSerialization.jsonObject(with: try contractAnswer()) as? [String: Any] ?? [:]
        var kit = withLogo["kit"] as? [String: Any] ?? [:]
        let sha = String(repeating: "b", count: 64)
        kit["logo"] = ["sha256": sha, "url": "/v1/brand/logo/\(sha)"]
        withLogo["kit"] = kit
        let logo = try AccountClient.decoder.decode(BrandKit.self, from: try JSONSerialization.data(withJSONObject: withLogo)).kit?.logo
        try expectEqual(logo?.sha256, sha)
        try expectEqual(logo?.url, "/v1/brand/logo/\(sha)")
    },
    Test("every line tafs cloud sends is read with no direction character, as the phones read them; what was signed is kept as sent") {
        var answer = try JSONSerialization.jsonObject(with: try contractAnswer()) as? [String: Any] ?? [:]
        var words = answer["words"] as? [String: Any] ?? [:]
        words["title"] = "Br\u{202E}and"
        var fields = words["fields"] as? [String: Any] ?? [:]
        fields["name"] = "Sender \u{2066}name"
        words["fields"] = fields
        answer["words"] = words
        var kit = answer["kit"] as? [String: Any] ?? [:]
        kit["name"] = "Acme \u{200F}support"
        answer["kit"] = kit
        let read = try AccountClient.decoder.decode(BrandKit.self, from: try JSONSerialization.data(withJSONObject: answer))
        let marks: [UInt32] = [0x202E, 0x2066, 0x200F]
        for s in [read.words.title, read.words.fields["name"] ?? "", read.kit?.name ?? ""] {
            try expect(!s.unicodeScalars.contains { marks.contains($0.value) }, s)
        }
        try expectEqual(read.kit?.kitSHA256.count, 64)
    },
    Test("a logo is uploaded only as a type tafs cloud takes and within its bytes, from its limits; tafs cloud checks again") {
        let limits = try AccountClient.decoder.decode(BrandKit.self, from: try contractAnswer()).limits.logo
        try expect(limits.accepts(type: "image/png", bytes: 200_000), "a PNG within the bytes")
        try expect(limits.accepts(type: "IMAGE/JPEG", bytes: 1_048_576), "a JPEG at the limit, its type in any case")
        try expect(!limits.accepts(type: "image/gif", bytes: 10_000), "a type it doesn't take")
        try expect(!limits.accepts(type: "image/png", bytes: 1_048_577), "one byte over")
        try expect(!limits.accepts(type: "image/png", bytes: 0), "an empty file")
    },
    Test("the brand kit is read from tafs cloud with GET /v1/brand, and nothing else is sent", awaiting: {
        let transport = CannedTransport([(200, String(decoding: try contractAnswer(), as: UTF8.self))])
        // A digest that matches nothing: the read is exactly one GET, and a kit that doesn't rebuild is unread, never drawn.
        let read = try await CloudClient(transport: transport, session: brandSession).brand(sha256: { _ in Data(count: 32) })
        try expectEqual(read.kitUnread, true)
        try expectEqual(read.kit, nil)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["GET /v1/brand"])
    }),
]
