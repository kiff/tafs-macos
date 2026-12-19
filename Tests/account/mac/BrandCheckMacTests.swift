import CryptoKit
import Foundation

/// Account › Brand's check before signing, as tafs cloud's contract pins it (kiff/tafs `contracts/brand-kit-v2-check.json`,
/// written by its tests, links by named slot): the Mac rebuilds the JCS bytes and their SHA-256 from the form itself, ties
/// the hosts and the prompt to it, and signs exactly that form. SHA-256 is CryptoKit's, as the app's.
private func sha256(_ data: Data) -> Data { Data(SHA256.hash(data: data)) }

/// A contract file's `answer`, read as tafs cloud's bytes are (`JCS.parse`), never through JSONSerialization.
private func contract(_ file: String) throws -> JCS.Value {
    guard let answer = try JCS.parse(try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(file)")))["answer"] else {
        throw Failure(description: "no answer in \(file)")
    }
    return answer
}

private let v2 = "brand-kit-v2-check.json"

/// The check's answer with one member changed, as bytes.
private func changed(_ key: String, _ value: JCS.Value) throws -> Data {
    guard case .object(var answer)? = try contract(v2)["answer"] else { throw Failure(description: "no check answer") }
    answer[key] = value
    return try JCS.canonical(.object(answer))
}

/// The check's signed form with one change made to it, its `jcs` and `kit_sha256` made again to match, so only the
/// change itself can refuse it.
private func rehashed(_ change: (inout [String: JCS.Value]) -> Void) throws -> Data {
    guard case .object(var answer)? = try contract(v2)["answer"],
          case .object(var form)? = answer["signed_form"] else { throw Failure(description: "no signed form") }
    change(&form)
    let bytes = try JCS.canonical(.object(form))
    answer["signed_form"] = .object(form)
    answer["jcs"] = .string(String(decoding: bytes, as: UTF8.self))
    answer["kit_sha256"] = .string(sha256(bytes).map { String(format: "%02x", $0) }.joined())
    return try JCS.canonical(.object(answer))
}

/// The signed form's links with one change.
private func links(_ change: @escaping (inout [String: JCS.Value]) -> Void) throws -> Data {
    try rehashed { form in
        guard case .object(var slots)? = form["links"] else { return }
        change(&slots)
        form["links"] = .object(slots)
    }
}

private let checkSession = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

let accountBrandCheckMacTests: [Test] = [
    Test("the pinned check rebuilds here byte for byte, its links by named slot, and its hosts in slot order with the support address's domain") {
        let vector = try contract(v2)
        let answer = try JCS.canonical(try vector["answer"] ?? .null)
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw Failure(description: "the pinned check isn't read") }
        try expectEqual(check.kitSHA256, "653aeae5ea9d5eae90b7e680854a1e3bf2f91bb986c7a465a33f1d1493c916ea")
        try expectEqual(String(decoding: check.jcs, as: UTF8.self), vector["answer"]?["jcs"]?.string)
        try expectEqual(check.hostsASCII, ["acme.example", "help.acme.example", "status.acme.example"])
        try expect(check.prompt.contains("acme.example, help.acme.example, status.acme.example"), "tafs cloud's prompt names the hosts")
        // The sheet draws the form tafs cloud normalised, never what was typed: the colour and the address's domain.
        try expectEqual(vector["request"]?["colours"]?["accent"]?.string, "#FF9A1A")
        try expectEqual(check.fields.accent, "#ff9a1a")
        try expectEqual(vector["request"]?["links"]?["support_email"]?.string, "Support@ACME.example")
        try expectEqual(check.fields.supportEmail, "Support@acme.example")
        try expectEqual(check.fields.website, "https://acme.example")
        try expectEqual(check.fields.support, "https://help.acme.example")
        try expectEqual(check.fields.otherLabel, "Status")
        try expectEqual(check.fields.otherURL, "https://status.acme.example")
    },
    Test("a check in the earlier form (links as a list) isn't this Mac's to sign: it doesn't read") {
        let answer = try JCS.canonical(try contract("brand-kit-check.json")["answer"] ?? .null)
        try expectEqual(BrandCheck.read(answer, sha256: sha256), nil)
    },
    Test("the typed fields go to tafs cloud as signed_form's shape 2: the contract's request reads back as itself, an empty slot absent") {
        let request = try contract(v2)["request"] ?? .null
        guard let fields = BrandKit.Fields(request) else { throw Failure(description: "the request isn't a kit's fields") }
        try expectEqual(fields.value, request)
        var none = fields
        none.terms = ""
        none.otherLabel = ""
        none.otherURL = ""
        guard case .object(let slots)? = none.value["links"] else { throw Failure(description: "no links") }
        try expectEqual(slots.keys.sorted(), ["privacy", "support", "support_email", "website"])
        // A slot sent as "", a slot that isn't a string, an unknown slot or a member more: no kit's fields.
        guard case .object(var form) = request, case .object(var linked)? = form["links"] else { throw Failure(description: "no request object") }
        linked["terms"] = .string("")
        form["links"] = .object(linked)
        try expectEqual(BrandKit.Fields(.object(form)), nil)
        linked["terms"] = .array([])
        form["links"] = .object(linked)
        try expectEqual(BrandKit.Fields(.object(form)), nil)
        linked["terms"] = nil
        linked["blog"] = .string("https://acme.example/blog")
        form["links"] = .object(linked)
        try expectEqual(BrandKit.Fields(.object(form)), nil)
    },
    Test("a check that doesn't rebuild here is never signed: a hash or JCS bytes that aren't the form's") {
        try expectEqual(BrandCheck.read(try changed("kit_sha256", .string(String(repeating: "0", count: 64))), sha256: sha256), nil)
        try expectEqual(BrandCheck.read(try changed("prompt", .string("\u{200B}")), sha256: sha256), nil)
        let jcs = try contract(v2)["answer"]?["jcs"]?.string ?? ""
        try expectEqual(BrandCheck.read(try changed("jcs", .string(jcs.replacingOccurrences(of: "Acme Ltd", with: "Acme Ltd "))), sha256: sha256), nil)
        let sha = try contract(v2)["answer"]?["kit_sha256"]?.string ?? ""
        try expectEqual(BrandCheck.read(try changed("kit_sha256", .string(sha.uppercased())), sha256: sha256), nil)
    },
    Test("the hosts shown are the signed form's own, in slot order: one missing, one more, another order or a look-alike is never signed") {
        for hosts in [["acme.example", "help.acme.example"], ["acme.example", "help.acme.example", "status.acme.example", "evil.example"],
                      ["help.acme.example", "acme.example", "status.acme.example"], ["аcme.example", "help.acme.example", "status.acme.example"]] {
            try expectEqual(BrandCheck.read(try changed("hosts_ascii", .array(hosts.map { .string($0) })), sha256: sha256), nil)
        }
        // The support address on another domain, rehashed, under the same hosts and prompt.
        let elsewhere = try links { $0["support_email"] = .string("help@evil.example") }
        try expectEqual(BrandCheck.read(elsewhere, sha256: sha256), nil)
        // A link that isn't https, or an address without its one @, names no host to show.
        try expectEqual(BrandCheck.read(try links { $0["website"] = .string("http://acme.example") }, sha256: sha256), nil)
        try expectEqual(BrandCheck.read(try links { $0["support_email"] = .string("support.acme.example") }, sha256: sha256), nil)
    },
    Test("the prompt the key is asked with names this kit: another sender, a missing host, a blank one or a direction character is never signed") {
        let prompt = try contract(v2)["answer"]?["prompt"]?.string ?? ""
        for other in [prompt.replacingOccurrences(of: "Acme support", with: "Someone else"),
                      prompt.replacingOccurrences(of: ", status.acme.example", with: ""), " ", prompt + "\u{202E}"] {
            try expectEqual(BrandCheck.read(try changed("prompt", .string(other)), sha256: sha256), nil)
        }
        // A direction character in a signed line, here the other link's label, rehashed: never drawn nor signed.
        let hidden = try links { $0["other"] = .object(["label": .string("Sta\u{202E}tus"), "url": .string("https://status.acme.example")]) }
        try expectEqual(BrandCheck.read(hidden, sha256: sha256), nil)
    },
    Test("signing sends PUT /v1/brand with the form's members exactly as checked and its hash beside them, no wrapper") {
        let answer = try JCS.canonical(try contract(v2)["answer"] ?? .null)
        guard let check = BrandCheck.read(answer, sha256: sha256) else { throw Failure(description: "no check read") }
        let act = KeyAct.signBrand(check)
        try expectEqual(act.method + " " + act.path, "PUT /v1/brand")
        let body = try JCS.parse(act.body)
        guard case .object(var members) = body, case .object(let form)? = try contract(v2)["answer"]?["signed_form"] else {
            throw Failure(description: "no body or form")
        }
        try expectEqual(members["fields"], nil)
        try expectEqual(members.removeValue(forKey: "kit_sha256")?.string, check.kitSHA256)
        try expectEqual(JCS.Value.object(members), JCS.Value.object(form))
        try expect(act.body == (try JCS.canonical(body)), "the body is its JCS bytes")
        try expectEqual(act.title(Words(language: "en", lines: [:])), check.prompt)
    },
    Test("the check is one POST /v1/brand/check of the fields' JCS bytes; a field tafs cloud refuses says its words and code", awaiting: {
        let request = try contract(v2)["request"] ?? .null
        guard let fields = BrandKit.Fields(request) else { throw Failure(description: "no fields") }
        let answer = try JCS.canonical(try contract(v2)["answer"] ?? .null)
        let transport = CannedTransport([(200, String(decoding: answer, as: UTF8.self))])
        let check = try await CloudClient(transport: transport, session: checkSession).brandCheck(fields, sha256: sha256)
        try expectEqual(check.kitSHA256, "653aeae5ea9d5eae90b7e680854a1e3bf2f91bb986c7a465a33f1d1493c916ea")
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

        let wrong = CannedTransport([(200, String(decoding: try changed("kit_sha256", .string(String(repeating: "0", count: 64))), as: UTF8.self))])
        do {
            _ = try await CloudClient(transport: wrong, session: checkSession).brandCheck(fields, sha256: sha256)
            throw Failure(description: "a check that doesn't rebuild was read")
        } catch let error as KIFFError {
            try expectEqual(error, KIFFError.unreadable)
        }
    }),
    Test("the preview is one POST /v1/brand/preview of the fields' JCS bytes, read as its reply's HTML; one without it is unreadable", awaiting: {
        let request = try contract(v2)["request"] ?? .null
        guard let fields = BrandKit.Fields(request) else { throw Failure(description: "no fields") }
        let answer = #"{"reply":{"html":"<p>Hello</p>","text":"Hello"},"owner":{"html":"<p>Owner</p>","text":"Owner"}}"#
        let transport = CannedTransport([(200, answer)])
        let preview = try await CloudClient(transport: transport, session: checkSession).brandPreview(fields)
        try expectEqual(preview, BrandPreview(replyHTML: "<p>Hello</p>", ownerHTML: "<p>Owner</p>"))
        try expectEqual(transport.sent.map { $0.method + " " + $0.path }, ["POST /v1/brand/preview"])
        try expectEqual(transport.sent.first?.body, try JCS.canonical(request))
        do {
            _ = try await CloudClient(transport: CannedTransport([(200, #"{"reply":{}}"#)]), session: checkSession).brandPreview(fields)
            throw Failure(description: "a preview without HTML was read")
        } catch let error as KIFFError {
            try expectEqual(error, KIFFError.unreadable)
        }
    }),
    Test("the preview view lets nothing run or load but data:: no script, every URL blocked but data:, and its rules compile") {
        try expect(BrandPreviewView.rules.contains(#""url-filter":".*"},"action":{"type":"block"}"#), "everything is blocked first")
        try expect(BrandPreviewView.rules.contains(#""url-filter":"^data:"},"action":{"type":"ignore-previous-rules"}"#), "then data: alone is let through")
        let rules = try JSONSerialization.jsonObject(with: Data(BrandPreviewView.rules.utf8)) as? [[String: Any]]
        try expectEqual(rules?.count, 2)
    },
    Test("a logo tafs cloud refuses says its words and code, as the field's") {
        let logo = try JCS.canonical(try contract("brand-kit-refused.json")["logo"] ?? .null)
        let refusal = CloudRefusal(status: 400, body: logo)
        try expectEqual(refusal.code, "brand_logo_type")
        try expect(!(refusal.error ?? "").isEmpty, "tafs cloud's words")
    },
]
