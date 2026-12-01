import Foundation

/// Account › Brand's logo: uploaded as base64 (`POST /v1/brand/logo`), named by the SHA-256 tafs cloud gives the PNG it
/// drew again, and read back only from `/v1/brand/logo/<that hash>`, kept only when its bytes hash to it.
private let logoSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

private func hex(_ data: Data) -> String { testSHA256(data).map { String(format: "%02x", $0) }.joined() }

let accountBrandLogoTests: [Test] = [
    Test("a logo's path is made only from a hash in tafs cloud's form: 64 lowercase hex digits") {
        let sha = String(repeating: "ab", count: 32)
        try expectEqual(BrandLogo.path(sha), "/v1/brand/logo/\(sha)")
        try expectEqual(BrandLogo.path(sha.uppercased()), nil)
        try expectEqual(BrandLogo.path(String(sha.dropLast())), nil)
        try expectEqual(BrandLogo.path("../../v1/me" + String(repeating: "a", count: 53)), nil)
        try expectEqual(BrandLogo.path("https://evil.example/logo.png"), nil)
    },
    Test("a logo is read from its own path only and kept only when its bytes hash to it; a hash out of form sends nothing", awaiting: {
        let bytes = "PNG bytes"
        let sha = hex(Data(bytes.utf8))
        let transport = CannedTransport([(200, bytes), (200, "other bytes")])
        let client = CloudClient(transport: transport, session: logoSession)
        let first = try await client.brandLogo(sha, hash: testSHA256)
        let other = try await client.brandLogo(sha, hash: testSHA256)
        let elsewhere = try await client.brandLogo("https://evil.example/x", hash: testSHA256)
        try expectEqual(first, Data(bytes.utf8))
        try expectEqual(other, nil)
        try expectEqual(elsewhere, nil)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["GET /v1/brand/logo/\(sha)", "GET /v1/brand/logo/\(sha)"])
    }),
    Test("a picked logo goes up as base64 and the kit takes tafs cloud's hash; one it refuses says its words, an answer out of form is unreadable", awaiting: {
        let sha = String(repeating: "0f", count: 32)
        let transport = CannedTransport([(200, #"{"sha256":"\#(sha)","width":512,"height":512}"#)])
        let uploaded = try await CloudClient(transport: transport, session: logoSession).uploadBrandLogo(Data([0x89, 0x50, 0x4E, 0x47]))
        try expectEqual(uploaded, sha)
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/brand/logo"])
        let body = try JSONSerialization.jsonObject(with: transport.sent[0].body) as? [String: String]
        try expectEqual(body, ["data": "iVBORw=="])

        let refusal = try JCS.canonical(try JCS.parse(try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit-refused.json")))["answer"]?["logo"] ?? .null)
        do {
            _ = try await CloudClient(transport: CannedTransport([(400, String(decoding: refusal, as: UTF8.self))]), session: logoSession).uploadBrandLogo(Data([1]))
            throw Failure(description: "a refused logo was taken")
        } catch let error as CloudRefusal {
            try expectEqual(error.code, "brand_logo_type")
        }
        do {
            _ = try await CloudClient(transport: CannedTransport([(200, #"{"sha256":"../me"}"#)]), session: logoSession).uploadBrandLogo(Data([1]))
            throw Failure(description: "a hash out of form was taken")
        } catch let error as KIFFError {
            try expectEqual(error, KIFFError.unreadable)
        }
    }),
    Test("tafs cloud's line for a check this Mac can't rebuild is read from its words, as the pin gives it") {
        let file = try JSONSerialization.jsonObject(with: try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/brand-kit.json"))) as? [String: Any]
        let answer = try JSONSerialization.data(withJSONObject: file?["answer"] ?? [:])
        let read = try AccountClient.decoder.decode(BrandKit.self, from: answer)
        try expect((read.words.checkUnread ?? "").contains("nothing was signed"), "check_unread says nothing was signed")
    },
]
