import Foundation

// The Mac's voice routes (`CloudClient.voiceConsent`, `giveVoiceConsent`, `withdrawVoiceConsent`, `startVoice`), each
// answered from kiff/tafs contracts/voice-call.json at the pin: the method, the path, the body sent, and the answer read.

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

private func contract() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/voice-call.json"))
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let answer = root["answer"] as? [String: Any] else {
        throw Failure(description: "contracts/voice-call.json has no answer")
    }
    return answer
}

/// Answers every request with one status and body, and keeps what was sent.
private final class Answering: Transport, @unchecked Sendable {
    let status: Int
    let body: Data
    var sent: [HTTPRequest] = []
    init(status: Int = 200, body: Any) throws {
        self.status = status
        self.body = try JSONSerialization.data(withJSONObject: body)
    }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        sent.append(request)
        return (status, body)
    }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        sent.append(request)
        return (status, body, nil)
    }
}

private func sentJSON(_ request: HTTPRequest?) throws -> [String: String] {
    guard let body = request?.body else { throw Failure(description: "no body sent") }
    return try (JSONSerialization.jsonObject(with: body) as? [String: String]) ?? [:]
}

let tafVoiceRoutesTests: [Test] = [
    Test("the voice read is GET /v1/me/voice, and consent A as served reads", awaiting: {
        let answer = try contract()
        let wire = try Answering(body: try (answer["consent_read"] as? [String: Any]).unwrap("consent_read"))
        let read = try await CloudClient(transport: wire, session: session).voiceConsent()
        try expectEqual(wire.sent.first?.method, "GET")
        try expectEqual(wire.sent.first?.path, "/v1/me/voice")
        try expect(read.on && !read.given, "calls on, consent not given yet")
    }),

    Test("the yes posts the version and SHA-256 of the words drawn, and reads consent as given", awaiting: {
        let answer = try contract()
        let wire = try Answering(body: try (answer["consent_given"] as? [String: Any]).unwrap("consent_given"))
        let given = try await CloudClient(transport: wire, session: session).giveVoiceConsent(version: "2026-12-06", sha256: "abc")
        try expectEqual(wire.sent.first?.method, "POST")
        try expectEqual(wire.sent.first?.path, "/v1/me/voice/consent")
        try expectEqual(try sentJSON(wire.sent.first), ["version": "2026-12-06", "sha256": "abc"])
        try expect(given.given, "given")
    }),

    Test("withdrawing is DELETE /v1/me/voice/consent", awaiting: {
        let answer = try contract()
        let wire = try Answering(body: try (answer["consent_read"] as? [String: Any]).unwrap("consent_read"))
        _ = try await CloudClient(transport: wire, session: session).withdrawVoiceConsent()
        try expectEqual(wire.sent.first?.method, "DELETE")
        try expectEqual(wire.sent.first?.path, "/v1/me/voice/consent")
    }),

    Test("a call starts on tafs cloud's id for the taf, escaped, with the language spoken, and the start reads", awaiting: {
        let answer = try contract()
        let start = try (answer["start"] as? [String: Any]).unwrap("start")
        let wire = try Answering(body: try (start["answer"] as? [String: Any]).unwrap("start.answer"))
        let read = try await CloudClient(transport: wire, session: session).startVoice(cloudID: "taf/1 x", lang: "en-GB")
        try expectEqual(wire.sent.first?.method, "POST")
        try expectEqual(wire.sent.first?.path, "/v1/tafs/\(CloudClient.escaped("taf/1 x"))/voice/session")
        try expect(!(wire.sent.first?.path ?? "").contains("taf/1"), "the id is one path part")
        try expectEqual(try sentJSON(wire.sent.first), (start["request"] as? [String: String]) ?? [:])
        try expect(!read.ticket.isEmpty && !read.voiceSession.isEmpty, "the one-time credentials read")
    }),

    Test("a call's start and a taf's message carry this Mac's time zone and its build, as every tafs cloud request does", awaiting: {
        // Dates and times are said where the person is, never in UTC: tafs cloud reads X-Time-Zone, else the account's.
        let before = CloudClient.deviceTimeZone
        CloudClient.deviceTimeZone = { "Pacific/Kiritimati" }
        defer { CloudClient.deviceTimeZone = before }
        // Talk, and a call's turns in the chat, are offered only from builds that read them: every request says this one.
        let app = CloudClient.app
        CloudClient.app = { "macos/16" }
        defer { CloudClient.app = app }
        let answer = try contract()
        let start = try (answer["start"] as? [String: Any]).unwrap("start")
        let wire = try Answering(body: try (start["answer"] as? [String: Any]).unwrap("start.answer"))
        let client = CloudClient(transport: wire, session: session)
        _ = try await client.startVoice(cloudID: "taf_1", lang: "en")
        try expectEqual(wire.sent.first?.headers["X-Time-Zone"], "Pacific/Kiritimati")
        try expectEqual(client.streamRequest("What's on today?", to: "taf_1")?.headers["X-Time-Zone"], "Pacific/Kiritimati")
        try expectEqual(client.resumeRequest("taf_1", run: "run_1")?.headers["X-Time-Zone"], "Pacific/Kiritimati")
        try expectEqual(wire.sent.first?.headers["X-Tafs-App"], "macos/16")
        try expectEqual(client.streamRequest("What's on today?", to: "taf_1")?.headers["X-Tafs-App"], "macos/16")
        try expectEqual(client.resumeRequest("taf_1", run: "run_1")?.headers["X-Tafs-App"], "macos/16")
        // Every request CloudClient builds sets the zone where it sets the language.
        for file in ["Sources/Core/base/CloudClient.swift", "Sources/Core/coach/Stream.swift"] {
            let source = try String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8)
            let language = source.components(separatedBy: "\"Accept-Language\": language,").count - 1
            let zone = source.components(separatedBy: "\"X-Time-Zone\": CloudClient.deviceTimeZone(),").count - 1
            try expect(language >= 2, "\(file) read: \(language)")
            try expectEqual(zone, language)
            let build = source.components(separatedBy: "\"X-Tafs-App\": CloudClient.app()").count - 1
            try expect(build == language, "\(file): each request with the language says the build (\(build) of \(language))")
        }
        // Every request a `CloudClient` extension builds says the build too, in any file: each tafs cloud request (KIFF's and
        // planque's, in their own clients' extensions, never carry it).
        var built = 0, said = 0
        let sources = FileManager.default.enumerator(atPath: "Sources")?.compactMap { $0 as? String }.filter { $0.hasSuffix(".swift") } ?? []
        for file in sources {
            let source = try String(contentsOf: URL(fileURLWithPath: "Sources/" + file), encoding: .utf8)
            for section in source.components(separatedBy: "\nextension ").dropFirst() where section.hasPrefix("CloudClient") {
                let requests = section.components(separatedBy: "HTTPRequest(").count - 1
                let headers = section.components(separatedBy: "\"X-Tafs-App\": CloudClient.app()").count - 1
                try expect(headers == requests, "\(file): \(requests) requests, \(headers) say the build")
                built += requests
                said += headers
            }
        }
        try expect(built >= 17, "the CloudClient extensions' requests were read: \(built)")
        // With no bundle build (a test, Core on Linux) it says build 0, below any minimum: never more than this copy reads.
        try expect(app().hasPrefix("macos/"), "the platform as tafs cloud names it")
    }),

    Test("a refused start throws tafs cloud's refusal, with its own line", awaiting: {
        let refused = try (try contract()["refused"] as? [[String: Any]]).unwrap("refused")
        let coach = try (refused.first { $0["code"] as? String == "coach" }).unwrap("coach refusal")
        var body = coach
        body.removeValue(forKey: "status")
        let wire = try Answering(status: coach["status"] as? Int ?? 403, body: body)
        do {
            _ = try await CloudClient(transport: wire, session: session).startVoice(cloudID: "setup", lang: "en")
            throw Failure(description: "a refused start must throw")
        } catch let refusal as CloudRefusal {
            try expectEqual(refusal.status, 403)
            try expect(refusal.why(try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))).contains("Coach"),
                       "tafs cloud's line is kept")
        }
    }),
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
