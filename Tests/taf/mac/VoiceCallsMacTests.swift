import AppKit
import Foundation

// The Mac's voice calls (`VoiceCalls`), as the iPhone's VoiceCallTests check theirs, against kiff/tafs
// contracts/voice-call.json at the pin: the yes names the words drawn and then starts the call on tafs cloud's id; a
// refused start says tafs cloud's line and opens nothing; a start answered after a sign-out or off screen opens nothing;
// and a refused microphone starts nothing.

private let session = Session(accessToken: "tok", expiresIn: 60, tenant: "t1", subject: "u1", deviceID: "dev_1")

private func contract() throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/voice-call.json"))
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let answer = root["answer"] as? [String: Any] else {
        throw Failure(description: "contracts/voice-call.json has no answer")
    }
    return answer
}

/// tafs cloud, answering by route from the contract; keeps every request.
private final class Cloud: Transport, @unchecked Sendable {
    var routes: [String: (Int, Data)] = [:]
    var sent: [HTTPRequest] = []
    func answer(_ key: String, _ status: Int = 200, _ body: Any) throws { routes[key] = (status, try JSONSerialization.data(withJSONObject: body)) }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        sent.append(request)
        let key = request.path.hasSuffix("/voice/session") ? "\(request.method) session" : "\(request.method) \(request.path)"
        guard let (status, body) = routes[key] else { return (404, Data("{}".utf8)) }
        return (status, body)
    }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        let (status, body) = try await send(request)
        return (status, body, nil)
    }
}

@MainActor private final class Line: VoiceLine {
    var opened = false
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?) {}
    func audio(_ pcm: Data) {}
    func close() {}
}

@MainActor private final class Dialer: VoiceDialer {
    var dialed: [URL] = []
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine { dialed.append(url); return Line() }
}

@MainActor private final class Sound: VoiceAudio {
    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool { true }
    func play(_ pcm: Data) {}
    func flush() {}
    func stop() {}
}

@MainActor private func calls(_ cloud: Cloud, dialer: Dialer, microphone: Bool = true,
                              notifications: NotificationCenter = NotificationCenter()) -> VoiceCalls {
    let calls = VoiceCalls(cloud: { CloudClient(transport: cloud, session: session) }, dialer: { dialer }, audio: { Sound() },
                           microphone: { microphone }, language: { "en-GB" }, notifications: notifications)
    // A taf's chat is up, as when Talk is clicked.
    calls.surfaceShown()
    return calls
}

/// Lets the app's notifications reach `VoiceCalls`, which takes them on the main actor.
@MainActor private func settle() async {
    for _ in 0..<4 { await Task.yield() }
    try? await Task.sleep(nanoseconds: 20_000_000)
    for _ in 0..<4 { await Task.yield() }
}

/// The contract's start, with a relay address that opens.
private func startAnswer() throws -> [String: Any] {
    var answer = try ((try contract()["start"] as? [String: Any])?["answer"] as? [String: Any]).unwrap("start.answer")
    answer["url"] = "wss://voice.example.test"
    return answer
}

let tafVoiceCallsMacTests: [Test] = [
    Test("Allow sends the version and hash of the words drawn, then starts the call on tafs cloud's id", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_read"] as Any?).unwrap("consent_read"))
        try cloud.answer("POST /v1/me/voice/consent", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        try expect(voice.talkable, "calls on, and consent A drawable")
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(voice.asking, .taf(cloudID: "taf_cloud_1", name: "Inbox summaries"))
        try expect(dialer.dialed.isEmpty, "nothing is dialled before consent A is given")
        await voice.allow()
        let yes = try (cloud.sent.first { $0.path == "/v1/me/voice/consent" }).unwrap("the yes")
        let words = try ((c["consent_read"] as? [String: Any])?["words"] as? [String: Any]).unwrap("words")
        try expectEqual(try JSONSerialization.jsonObject(with: yes.body) as? [String: String],
                        ["version": words["version"] as? String ?? "", "sha256": words["sha256"] as? String ?? ""])
        let start = try (cloud.sent.first { $0.path.hasSuffix("/voice/session") }).unwrap("the start")
        try expectEqual(start.path, "/v1/tafs/taf_cloud_1/voice/session")
        try expectEqual(voice.call?.name, "Inbox summaries")
        try expectEqual(dialer.dialed.first?.absoluteString, "wss://voice.example.test")
    }),

    Test("a refused start says tafs cloud's line on that taf's chat, and opens nothing", awaiting: { @MainActor in
        let c = try contract()
        let refused = try ((c["refused"] as? [[String: Any]])?.first { $0["code"] as? String == "voice_open" }).unwrap("voice_open")
        var body = refused
        body.removeValue(forKey: "status")
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", refused["status"] as? Int ?? 409, body)
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(voice.error, refused["line"] as? String)
        try expectEqual(voice.errorTaf, "taf_cloud_1")
        try expect(voice.call == nil && dialer.dialed.isEmpty, "nothing opens")
    }),

    Test("a start answered after a sign-out, with another app in front, hidden, or after the chat went, opens nothing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        // The app's own notifications, whatever screen is up: another app in front, then the app hidden, each keep a
        // start from opening; back in front, it opens.
        let app = NotificationCenter()
        let away = calls(cloud, dialer: dialer, notifications: app)
        await away.load()
        for name in [NSApplication.didResignActiveNotification, NSApplication.didHideNotification] {
            app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            await settle()
            app.post(name: name, object: nil)
            await settle()
            try expect(!away.onScreen, "\(name.rawValue): off screen")
            await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
            try expect(away.call == nil && dialer.dialed.isEmpty, "\(name.rawValue): no microphone runs unseen")
        }
        app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await settle()
        await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(dialer.dialed.count, 1)
        // Leaving the chat ends the call it drew, and a start that answers after the chat went opens nothing.
        away.surfaceGone()
        try expect(away.call == nil, "the call ends with the last view that drew it")
        await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(dialer.dialed.count, 1)
        dialer.dialed = []
        let signedOut = calls(cloud, dialer: dialer)
        await signedOut.load()
        signedOut.signedOut()
        try expect(signedOut.read == nil, "nothing of the account stays")
        await signedOut.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expect(signedOut.call == nil && dialer.dialed.isEmpty, "after a sign-out nothing opens")
    }),

    Test("a refused microphone starts nothing and says how to allow it", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        let voice = calls(cloud, dialer: dialer, microphone: false)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(voice.error, Words.app("voice.call.mic_refused"))
        try expect(!cloud.sent.contains { $0.path.hasSuffix("/voice/session") }, "no start sent")
    }),
]

private extension Optional {
    func unwrap(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
