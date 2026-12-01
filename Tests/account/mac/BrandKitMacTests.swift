import CryptoKit
import Foundation

/// Account › Brand's kit is kept only when its `kit_sha256` rebuilds from `signed_form` (JCS, RFC 8785), as the iPhone's
/// read: SHA-256 here is CryptoKit's, as the app's.
private func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

private func contract() throws -> [String: Any] {
    let file = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit.json"))) as? [String: Any]
    guard let answer = file?["answer"] as? [String: Any] else { throw Failure(description: "no answer in the brand kit contract") }
    return answer
}

let accountBrandKitMacTests: [Test] = [
    Test("Account › Brand's model reads the kit once and keeps it; a read that fails keeps what was shown and says why", awaiting: { @MainActor in
        let answer = try JSONSerialization.data(withJSONObject: try contract())
        var fail = false
        let model = BrandModel(read: {
            if fail { throw KIFFError.unreadable }
            return try BrandKit.read(answer, sha256: sha256)
        })
        await model.load()
        let first = model.brand
        try expectEqual(first?.kit?.name, "Acme support")
        try expectEqual(model.error, nil)
        fail = true
        await model.load()
        try expectEqual(model.brand, first)
        try expect(model.error != nil, "a failed read says so")
    }),
    Test("a brand colour reads only as #rrggbb") {
        try expect(BrandView.colour("#ff9a1a") != nil, "tafs cloud's form")
        try expect(BrandView.colour("ff9a1a") != nil, "without its #")
        try expectEqual(BrandView.colour("#ff9a1"), nil)
        try expectEqual(BrandView.colour("red"), nil)
    },
    Test("the pinned kit rebuilds its kit_sha256 from signed_form, so it's kept as the kit mail uses") {
        let read = try BrandKit.read(try JSONSerialization.data(withJSONObject: try contract()), sha256: sha256)
        try expectEqual(read.kitUnread, false)
        try expectEqual(read.kit?.name, "Acme support")
    },
    Test("a kit whose hash doesn't rebuild is unread, never drawn: another hash, or a signed field changed under it") {
        var answer = try contract()
        var kit = answer["kit"] as? [String: Any] ?? [:]
        kit["kit_sha256"] = String(repeating: "0", count: 64)
        answer["kit"] = kit
        let wrongHash = try BrandKit.read(try JSONSerialization.data(withJSONObject: answer), sha256: sha256)
        try expectEqual(wrongHash.kit, nil)
        try expectEqual(wrongHash.kitUnread, true)
        var changed = try contract()
        var kit2 = changed["kit"] as? [String: Any] ?? [:]
        var form = kit2["signed_form"] as? [String: Any] ?? [:]
        form["signature"] = "Someone else"
        kit2["signed_form"] = form
        changed["kit"] = kit2
        let tampered = try BrandKit.read(try JSONSerialization.data(withJSONObject: changed), sha256: sha256)
        try expectEqual(tampered.kit, nil)
        try expectEqual(tampered.kitUnread, true)
        // What's drawn must be what was signed: a top-level name, link or logo that differs from signed_form, with the hash
        // still matching signed_form, is unread too.
        for change in ["name", "link", "logo"] {
            var drawnElse = try contract()
            var k = drawnElse["kit"] as? [String: Any] ?? [:]
            switch change {
            case "name": k["name"] = "Someone else"
            case "link":
                var links = k["links"] as? [[String: Any]] ?? []
                links[0]["url"] = "https://elsewhere.example/privacy"
                k["links"] = links
            default: k["logo"] = ["sha256": String(repeating: "c", count: 64), "url": "/v1/brand/logo/x"]
            }
            drawnElse["kit"] = k
            let differs = try BrandKit.read(try JSONSerialization.data(withJSONObject: drawnElse), sha256: sha256)
            try expectEqual(differs.kit, nil)
            try expectEqual(differs.kitUnread, true)
        }
        // A link's host sent for another site than its signed URL names is unread: the host drawn is the URL's own.
        var otherHost = try contract()
        var k3 = otherHost["kit"] as? [String: Any] ?? [:]
        var links3 = k3["links"] as? [[String: Any]] ?? []
        links3[0]["host_ascii"] = "evil.example"
        k3["links"] = links3
        otherHost["kit"] = k3
        try expectEqual(try BrandKit.read(try JSONSerialization.data(withJSONObject: otherHost), sha256: sha256).kitUnread, true)
        // A direction character in a signed line: signed and hashed as it is, but the screen would draw it without the mark,
        // so the kit is unread, never drawn as something other than what was signed.
        var marked = try contract()
        var k4 = marked["kit"] as? [String: Any] ?? [:]
        var form4 = k4["signed_form"] as? [String: Any] ?? [:]
        form4["name"] = "Acme\u{202E} support"
        k4["signed_form"] = form4
        k4["name"] = "Acme\u{202E} support"
        let formData = try JSONSerialization.data(withJSONObject: form4)
        k4["kit_sha256"] = sha256(try JCS.canonical(try JCS.parse(formData))).map { String(format: "%02x", $0) }.joined()
        marked["kit"] = k4
        let bidi = try BrandKit.read(try JSONSerialization.data(withJSONObject: marked), sha256: sha256)
        try expectEqual(bidi.kit, nil)
        try expectEqual(bidi.kitUnread, true)
        // No kit at all is no kit, not an unread one.
        var none = try contract()
        none["kit"] = NSNull()
        let empty = try BrandKit.read(try JSONSerialization.data(withJSONObject: none), sha256: sha256)
        try expectEqual(empty.kit, nil)
        try expectEqual(empty.kitUnread, false)
    },
]
