import CryptoKit
import Foundation

/// Account › Brand's check before signing, as tafs cloud's contract pins it (kiff/tafs `contracts/brand-kit-check.json`,
/// written by its tests): the Mac rebuilds the JCS bytes and their SHA-256 from the form itself, ties the hosts and the
/// prompt to it, and signs exactly that form. SHA-256 is CryptoKit's, as the app's.
private func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

/// A contract file's `answer`, read as tafs cloud's bytes are (`JCS.parse`), never through JSONSerialization.
private func contract(_ file: String) throws -> JCS.Value {
    guard let answer = try JCS.parse(try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(file)")))["answer"] else {
        throw Failure(description: "no answer in \(file)")
    }
    return answer
}

/// The check's answer with one member changed, as bytes.
private func changed(_ key: String, _ value: JCS.Value) throws -> Data {
    guard case .object(var answer)? = try contract("brand-kit-check.json")["answer"] else { throw Failure(description: "no check answer") }
    answer[key] = value
    return try JCS.canonical(.object(answer))
}

/// The check's signed form with one change made to it, its `jcs` and `kit_sha256` made again to match, so only the
/// change itself can refuse it.
private func rehashed(_ change: (inout [String: JCS.Value]) -> Void) throws -> Data {
    guard case .object(var answer)? = try contract("brand-kit-check.json")["answer"],
          case .object(var form)? = answer["signed_form"] else { throw Failure(description: "no signed form") }
    change(&form)
    let bytes = try JCS.canonical(.object(form))
    answer["signed_form"] = .object(form)
    answer["jcs"] = .string(String(decoding: bytes, as: UTF8.self))
    answer["kit_sha256"] = .string(sha256(bytes).map { String(format: "%02x", $0) }.joined())
    return try JCS.canonical(.object(answer))
}

private let checkSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

let accountBrandCheckMacTests: [Test] = [
    Test("the pinned check rebuilds here byte for byte: its JCS from the signed form, a quote and a backslash as RFC 8785 writes them, and its hash") {
        let vector = try contract("brand-kit-check.json")
        let answer = try JCS.canonical(try vector["answer"] ?? .null)
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw Failure(description: "the pinned check isn't read") }
        try expectEqual(check.kitSHA256, "88fc8125f27f8f293dd7a30506f030d69dbf98e17f665effda81dd860e250e19")
        try expectEqual(String(decoding: check.jcs, as: UTF8.self), vector["answer"]?["jcs"]?.string)
        try expect(String(decoding: check.jcs, as: UTF8.self).contains(#"Acme \"support\" \\ team"#), "escaped as RFC 8785 writes them")
        try expectEqual(check.hostsASCII, ["acme.example", "play.google.com"])
        try expect(check.prompt.contains("acme.example, play.google.com"), "tafs cloud's prompt names the hosts")
        // The sheet draws the form tafs cloud normalised, never what was typed: the colour as it will be signed.
        try expectEqual(vector["request"]?["colours"]?["accent"]?.string, "#FF9A1A")
        try expectEqual(check.fields.accent, "#ff9a1a")
        try expectEqual(check.fields.signature, #"Acme "support" \ team"#)
        try expectEqual(check.fields.links.map(\.url), ["https://acme.example/privacy", "https://play.google.com/store/apps/details?id=example.acme"])
    },
    Test("the typed fields go to tafs cloud as signed_form's shape: the contract's request reads back as itself") {
        let request = try contract("brand-kit-check.json")["request"] ?? .null
        guard let fields = BrandKit.Fields(request) else { throw Failure(description: "the request isn't a kit's fields") }
        try expectEqual(fields.value, request)
        try expectEqual(fields.footer.keys.sorted(), ["en", "fr"])
        try expectEqual(fields.logoSHA256, "")
        // A form with a member more, or one of another shape, is no kit's fields.
        guard case .object(var form) = request else { throw Failure(description: "no request object") }
        form["extra"] = .string("x")
        try expectEqual(BrandKit.Fields(.object(form)), nil)
        form["extra"] = nil
        form["links"] = .array([.object(["label": .string("Privacy"), "url": .string("https://acme.example/privacy"), "host": .string("evil.example")])])
        try expectEqual(BrandKit.Fields(.object(form)), nil)
        form["links"] = .array([])
        form["footer"] = .object(["en": .array([])])
        try expectEqual(BrandKit.Fields(.object(form)), nil)
    },
    Test("a kit read back gives the fields it was signed with, so editing starts from them") {
        let kit = try JCS.canonical(try contract("brand-kit.json"))
        guard let read = try BrandKit.read(kit, sha256: sha256).kit else { throw Failure(description: "no kit read") }
        let fields = BrandKit.Fields(read)
        try expectEqual(fields.value, try contract("brand-kit.json")["kit"]?["signed_form"])
    },
    Test("a check that doesn't rebuild here is never signed: a hash or JCS bytes that aren't the form's") {
        try expectEqual(BrandCheck.read(try changed("kit_sha256", .string(String(repeating: "0", count: 64))), sha256: sha256), nil)
        let jcs = try contract("brand-kit-check.json")["answer"]?["jcs"]?.string ?? ""
        try expectEqual(BrandCheck.read(try changed("jcs", .string(jcs.replacingOccurrences(of: "Acme Ltd", with: "Acme Ltd "))), sha256: sha256), nil)
        // Upper-case hex isn't the hash tafs cloud writes.
        let sha = try contract("brand-kit-check.json")["answer"]?["kit_sha256"]?.string ?? ""
        try expectEqual(BrandCheck.read(try changed("kit_sha256", .string(sha.uppercased())), sha256: sha256), nil)
    },
    Test("the hosts shown are the signed form's own: one that isn't a signed link's, a missing one, or another order is never signed") {
        for hosts in [["acme.example"], ["acme.example", "evil.example"], ["play.google.com", "acme.example"],
                      ["acme.example", "play.google.com", "evil.example"], ["аcme.example", "play.google.com"]] {
            let answer = try changed("hosts_ascii", .array(hosts.map { .string($0) }))
            try expectEqual(BrandCheck.read(answer, sha256: sha256), nil)
        }
        // A form linking elsewhere, rehashed, under the same hosts and prompt: the hosts aren't the form's.
        let elsewhere = try rehashed { form in
            form["links"] = .array([.object(["label": .string("Privacy"), "url": .string("https://evil.example/privacy")]),
                                    .object(["label": .string("App"), "url": .string("https://play.google.com/store/apps/details?id=example.acme")])])
        }
        try expectEqual(BrandCheck.read(elsewhere, sha256: sha256), nil)
        // A link that isn't https names no host to show.
        let plain = try rehashed { form in form["links"] = .array([.object(["label": .string("Privacy"), "url": .string("http://acme.example/privacy")])]) }
        try expectEqual(BrandCheck.read(plain, sha256: sha256), nil)
    },
    Test("the prompt the key is asked with names this kit: another sender, a missing host, a blank one or a direction character is never signed") {
        let prompt = try contract("brand-kit-check.json")["answer"]?["prompt"]?.string ?? ""
        for other in [prompt.replacingOccurrences(of: "Acme support", with: "Someone else"),
                      prompt.replacingOccurrences(of: ", play.google.com", with: ""), " ", prompt + "\u{202E}"] {
            try expectEqual(BrandCheck.read(try changed("prompt", .string(other)), sha256: sha256), nil)
        }
        // A direction character in a signed line, rehashed: never drawn nor signed.
        let hidden = try rehashed { form in form["signature"] = .string("Acme\u{202E} team") }
        try expectEqual(BrandCheck.read(hidden, sha256: sha256), nil)
    },
    Test("signing sends PUT /v1/brand with the form's members exactly as checked and its hash beside them, no wrapper, on the key, under tafs cloud's prompt") {
        let answer = try JCS.canonical(try contract("brand-kit-check.json")["answer"] ?? .null)
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw Failure(description: "no check read") }
        let act = KeyAct.signBrand(check)
        try expectEqual(act.method + " " + act.path, "PUT /v1/brand")
        // The form's members at the top level, as tafs cloud's `kitFieldsOf` reads the body, with `kit_sha256` beside them.
        let body = try JCS.parse(act.body)
        guard case .object(var members) = body, case .object(let form)? = try contract("brand-kit-check.json")["answer"]?["signed_form"] else {
            throw Failure(description: "no body or form")
        }
        try expectEqual(members["fields"], nil)
        try expectEqual(members.removeValue(forKey: "kit_sha256")?.string, check.kitSHA256)
        try expectEqual(JCS.Value.object(members), JCS.Value.object(form))
        try expect(act.body == (try JCS.canonical(body)), "the body is its JCS bytes")
        try expectEqual(act.title(Words(language: "en", lines: [:])), check.prompt)
    },
    Test("the check is one POST /v1/brand/check of the fields' JCS bytes; a field tafs cloud refuses says its words and code", awaiting: {
        let request = try contract("brand-kit-check.json")["request"] ?? .null
        guard let fields = BrandKit.Fields(request) else { throw Failure(description: "no fields") }
        let answer = try JCS.canonical(try contract("brand-kit-check.json")["answer"] ?? .null)
        let transport = CannedTransport([(200, String(decoding: answer, as: UTF8.self))])
        let check = try await CloudClient(transport: transport, session: checkSession).brandCheck(fields, sha256: sha256)
        try expectEqual(check.kitSHA256, "88fc8125f27f8f293dd7a30506f030d69dbf98e17f665effda81dd860e250e19")
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/brand/check"])
        try expectEqual(transport.sent.first?.body, try JCS.canonical(request))

        let refusal = try JCS.canonical(try contract("brand-kit-refused.json")["field"] ?? .null)
        let refused = CannedTransport([(400, String(decoding: refusal, as: UTF8.self))])
        do {
            _ = try await CloudClient(transport: refused, session: checkSession).brandCheck(fields, sha256: sha256)
            throw Failure(description: "a refused field was read as a check")
        } catch let error as CloudRefusal {
            try expectEqual(error.code, "brand_contrast")
            try expect((error.error ?? "").contains("too close"), "tafs cloud's words, as sent")
        }

        // An answer the Mac can't rebuild is unreadable, never a check.
        let wrong = CannedTransport([(200, String(decoding: try changed("kit_sha256", .string(String(repeating: "0", count: 64))), as: UTF8.self))])
        do {
            _ = try await CloudClient(transport: wrong, session: checkSession).brandCheck(fields, sha256: sha256)
            throw Failure(description: "a check that doesn't rebuild was read")
        } catch let error as KIFFError {
            try expectEqual(error, KIFFError.unreadable)
        }
    }),
    Test("a logo tafs cloud refuses says its words and code, as the field's") {
        let logo = try JCS.canonical(try contract("brand-kit-refused.json")["logo"] ?? .null)
        let refusal = CloudRefusal(status: 400, body: logo)
        try expectEqual(refusal.code, "brand_logo_type")
        try expect(!(refusal.error ?? "").isEmpty, "tafs cloud's words")
    },
]
