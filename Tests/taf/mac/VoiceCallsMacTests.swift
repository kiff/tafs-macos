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
    /// What the app said to the relay, in order.
    var texts: [String] = []
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?) { texts.append(message) }
    func audio(_ pcm: Data) {}
    func close() {}
}

@MainActor private final class Dialer: VoiceDialer {
    var dialed: [URL] = []
    /// The call's session, as the relay's side of the line: the test speaks for the relay through it.
    weak var listener: VoiceLineListener?
    /// The last line dialled.
    private(set) var line = Line()
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine {
        dialed.append(url)
        self.listener = listener
        line = Line()
        return line
    }
}

@MainActor private final class Sound: VoiceAudio {
    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool { true }
    func play(_ pcm: Data) {}
    func flush() {}
    func stop() {}
}

/// How many times the microphone was asked for (set and read on the main actor only).
private final class MicrophoneAsks: @unchecked Sendable { var count = 0 }

/// Whether the app is the active one, as the test sets it (set and read on the main actor only).
private final class Active: @unchecked Sendable { var now = true }

@MainActor private func calls(_ cloud: Transport, dialer: Dialer, microphone: Bool = true,
                              notifications: NotificationCenter = NotificationCenter(),
                              workspace: NotificationCenter = NotificationCenter(),
                              distributed: NotificationCenter = NotificationCenter(), active: Active = Active()) -> VoiceCalls {
    let calls = VoiceCalls(cloud: { CloudClient(transport: cloud, session: session) }, dialer: { dialer }, audio: { Sound() },
                           microphone: { microphone }, language: { "en-GB" }, notifications: notifications, workspace: workspace,
                           distributed: distributed, isActive: { active.now })
    // The taf's chat is up, as when Talk is clicked.
    calls.surfaceShown(taf: "taf_cloud_1")
    return calls
}

/// tafs cloud, holding the call's start until `release()`: what lands in between happens while the start is on its way.
private final class Holding: Transport, @unchecked Sendable {
    let inner: Cloud
    private var held: CheckedContinuation<Void, Never>?
    private(set) var holding = false
    init(_ inner: Cloud) { self.inner = inner }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        if request.path.hasSuffix("/voice/session") {
            await withCheckedContinuation { (go: CheckedContinuation<Void, Never>) in held = go; holding = true }
        }
        return try await inner.send(request)
    }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        let (status, body) = try await send(request)
        return (status, body, nil)
    }
    func release() { held?.resume(); held = nil }
}

/// tafs cloud, holding the End until `release()`: a start made in between must wait for it.
private final class HoldingEnd: Transport, @unchecked Sendable {
    let inner: Cloud
    private var held: CheckedContinuation<Void, Never>?
    private(set) var holding = false
    init(_ inner: Cloud) { self.inner = inner }
    func send(_ request: HTTPRequest) async throws -> (status: Int, body: Data) {
        if request.path == "/v1/me/voice/end" {
            await withCheckedContinuation { (go: CheckedContinuation<Void, Never>) in held = go; holding = true }
        }
        return try await inner.send(request)
    }
    func exchange(_ request: HTTPRequest) async throws -> (status: Int, body: Data, etag: String?) {
        let (status, body) = try await send(request)
        return (status, body, nil)
    }
    func release() { held?.resume(); held = nil }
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

    Test("a start answered after a sign-out, out of view, or after its chat went or gave way to another taf's, opens nothing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        // The app's and the system's own notifications, whatever screen is up: each way out of view keeps a start from
        // opening, and each but another app in front ends a call that's open; back in view, a start opens.
        let app = NotificationCenter(), system = NotificationCenter(), shared = NotificationCenter(), active = Active()
        let away = calls(cloud, dialer: dialer, notifications: app, workspace: system, distributed: shared, active: active)
        await away.load()
        // These come back whatever app is in front: on screen only while this app is the active one.
        let back: [(NotificationCenter, Notification.Name)] = [(app, NSWindow.didDeminiaturizeNotification),
                                                              (system, NSWorkspace.screensDidWakeNotification),
                                                              (system, NSWorkspace.sessionDidBecomeActiveNotification)]
        let ending: [(NotificationCenter, Notification.Name)] = [(app, NSApplication.didHideNotification),
                                                                (app, NSWindow.didMiniaturizeNotification),
                                                                (system, NSWorkspace.screensDidSleepNotification),
                                                                (system, NSWorkspace.sessionDidResignActiveNotification),
                                                                (shared, VoiceCalls.screenLocked)]
        for (center, name) in ending + [(app, NSApplication.didResignActiveNotification)] {
            shared.post(name: VoiceCalls.screenUnlocked, object: nil)
            app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            await settle()
            center.post(name: name, object: nil)
            await settle()
            try expect(!away.onScreen, "\(name.rawValue): off screen")
            await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
            try expect(away.call == nil && dialer.dialed.isEmpty, "\(name.rawValue): no microphone runs unseen")
        }
        shared.post(name: VoiceCalls.screenUnlocked, object: nil)
        for (center, name) in back {
            for isActive in [false, true] {
                app.post(name: NSApplication.didResignActiveNotification, object: nil)
                await settle()
                active.now = isActive
                center.post(name: name, object: nil)
                await settle()
                try expect(away.onScreen == isActive, "\(name.rawValue), active \(isActive)")
            }
        }
        // Locked: nothing comes back on screen until the unlock, and then only for the active app.
        shared.post(name: VoiceCalls.screenLocked, object: nil)
        await settle()
        active.now = true
        for (center, name) in back + [(app, NSApplication.didBecomeActiveNotification)] {
            center.post(name: name, object: nil)
            await settle()
            try expect(!away.onScreen, "\(name.rawValue) behind the lock: off screen")
        }
        active.now = false
        shared.post(name: VoiceCalls.screenUnlocked, object: nil)
        await settle()
        try expect(!away.onScreen, "unlocked with another app in front: off screen")
        app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await settle()
        try expect(away.onScreen, "unlocked, then active: on screen")
        shared.post(name: VoiceCalls.screenLocked, object: nil)
        await settle()
        active.now = true
        shared.post(name: VoiceCalls.screenUnlocked, object: nil)
        await settle()
        try expect(away.onScreen, "unlocked as the active app: on screen")
        // A call that's open ends on each way out of view but another app in front.
        for (center, name) in ending {
            shared.post(name: VoiceCalls.screenUnlocked, object: nil)
            app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
            await settle()
            await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
            try expect(away.call != nil, "\(name.rawValue): the call opens in view")
            center.post(name: name, object: nil)
            await settle()
            try expect(away.call == nil, "\(name.rawValue): the call ends out of view")
        }
        shared.post(name: VoiceCalls.screenUnlocked, object: nil)
        app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await settle()
        await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        app.post(name: NSApplication.didResignActiveNotification, object: nil)
        await settle()
        try expect(away.call != nil, "another app in front: the call goes on")
        // Leaving the chat ends the call it drew, and a start that answers after the chat went opens nothing.
        away.surfaceGone(taf: "taf_cloud_1")
        try expect(away.call == nil, "the call ends once no chat of its taf is up")
        app.post(name: NSApplication.didBecomeActiveNotification, object: nil)
        await settle()
        let opened = dialer.dialed.count
        await away.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(dialer.dialed.count, opened)
        // Moving to another taf's chat (its view up before the first one's goes): the first taf's start opens nothing.
        let moved = calls(cloud, dialer: dialer)
        await moved.load()
        moved.surfaceShown(taf: "taf_cloud_2")
        moved.surfaceGone(taf: "taf_cloud_1")
        await moved.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expect(moved.call == nil, "taf 1's start never opens over taf 2's chat")
        try expectEqual(dialer.dialed.count, opened)
        dialer.dialed = []
        let signedOut = calls(cloud, dialer: dialer)
        await signedOut.load()
        signedOut.signedOut()
        try expect(signedOut.read == nil, "nothing of the account stays")
        await signedOut.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expect(signedOut.call == nil && dialer.dialed.isEmpty, "after a sign-out nothing opens")
    }),

    Test("a start still on its way when the person signs out opens nothing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let held = Holding(cloud)
        let voice = calls(held, dialer: dialer)
        await voice.load()
        let talking = Task { @MainActor in await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries") }
        for _ in 0..<200 where !held.holding { await settle() }
        try expect(held.holding, "the start is on its way")
        voice.signedOut()
        held.release()
        await talking.value
        try expect(voice.call == nil && dialer.dialed.isEmpty, "signed out while it was on its way: nothing opens")
        try expect(!voice.busy, "nothing stays busy")
    }),

    Test("a call the relay ends closes its window by itself, says why on that taf's chat, and is counted once for the chat's landing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        let relay = try dialer.listener.unwrap("the call's session")
        relay.lineOpened()
        relay.lineText(#"{"type":"state","state":"listening"}"#)
        try expect(voice.call != nil, "an open call stays")
        try expect(voice.ended == nil, "an open call isn't an end")
        relay.lineText(#"{"type":"ended","reason":"quiet"}"#)
        try expect(voice.call == nil, "never left on a dead call")
        try expectEqual(voice.errorTaf, "taf_cloud_1")
        try expect(!(voice.error ?? "").isEmpty, "why it ended, on that taf's chat")
        try expectEqual(voice.ended, CallLanding.Ended(cloudID: "taf_cloud_1", count: 1))
        relay.lineText(#"{"type":"ended","reason":"time"}"#)
        try expect(voice.ended?.count == 1, "one end, counted once")
        // The chat of that taf lands once for it; another taf's chat, or the same end seen again, doesn't.
        try expect(CallLanding.lands(voice.ended, chat: "taf_cloud_1", landed: nil))
        try expect(!CallLanding.lands(voice.ended, chat: "taf_cloud_1", landed: 1))
        try expect(!CallLanding.lands(voice.ended, chat: "taf_cloud_2", landed: nil))
        try expect(!CallLanding.lands(voice.ended, chat: nil, landed: nil))
        try expect(!CallLanding.lands(nil, chat: "taf_cloud_1", landed: nil))
    }),
    Test("a call made small hangs up when its chat goes, as on Android and the iPhone: no call goes on out of sight", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        let relay = try dialer.listener.unwrap("the call's session")
        relay.lineOpened()
        relay.lineText(#"{"type":"state","state":"listening"}"#)
        voice.makeSmall(true)
        try expect(voice.small && voice.call != nil, "small, and going on")
        voice.surfaceGone(taf: "taf_cloud_1")
        try expect(voice.call == nil, "the chat went: the call ends")
        try expect(dialer.line.texts.contains(VoiceRelay.hangup), "and the relay is told")
        try expect(!voice.small && !voice.muted && voice.openedAt == nil, "the bar goes with it")
    }),

    Test("a call made small keeps going, mutes, counts its time from its first state, reads the chat once per send, and its end clears the bar", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = calls(cloud, dialer: dialer)
        voice.makeSmall(true)
        try expect(!voice.small, "no call, nothing to make small")
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        let relay = try dialer.listener.unwrap("the call's session")
        relay.lineOpened()
        try expect(voice.openedAt == nil, "not open until the relay says so")
        relay.lineText(#"{"type":"state","state":"listening"}"#)
        try expect(voice.openedAt != nil, "the bar's time counts from the first state")
        voice.makeSmall(true)
        try expect(voice.small, "made small")
        try expect(voice.call != nil, "and the call goes on")
        voice.mute(true)
        try expect(voice.muted, "muted")
        relay.lineText(#"{"type":"sent","message":"m1","text":"Draft a reply to Acme"}"#)
        try expectEqual(voice.sent, CallLanding.Ended(cloudID: "taf_cloud_1", count: 1))
        relay.lineText(#"{"type":"state","state":"thinking"}"#)
        try expect(voice.sent?.count == 1, "once per send")
        relay.lineText(#"{"type":"sent","message":"m2","text":"And file the invoice"}"#)
        try expect(voice.sent?.count == 2, "the next send, read again")
        voice.makeSmall(false)
        try expect(!voice.small, "a click on the bar opens the window again")
        voice.makeSmall(true)
        relay.lineText(#"{"type":"ended","reason":"time"}"#)
        try expect(voice.call == nil, "ended")
        try expect(!voice.small && !voice.muted && voice.openedAt == nil, "the bar's state goes with the call")
        let now = Date()
        try expectEqual(VoiceCallBar.time(since: now.addingTimeInterval(-58), now: now), "0:58")
        try expectEqual(VoiceCallBar.time(since: now.addingTimeInterval(-605), now: now), "10:05")
        try expectEqual(VoiceCallBar.time(since: nil, now: now), "0:00")
    }),

    Test("the person's own hang-up closes the window with no line, and still counts as an end", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try dialer.listener.unwrap("the call's session").lineOpened()
        voice.hangUp()
        try expect(voice.call == nil, "closed")
        try expect(voice.error == nil, "no line: they chose it")
        try expectEqual(voice.ended?.count, 1)
        // The chat reads its thread again and lands, wired in CoachView.
        let view = try String(contentsOf: URL(fileURLWithPath: "Sources/App/coach/CoachView.swift"), encoding: .utf8)
        try expect(view.contains("guard CallLanding.lands(ended, chat: talk?.cloudID, landed: landedCall) else { return }"))
        try expect(view.contains("await model.callEnded()"))
    }),

    Test("End names the call this Mac opened to tafs cloud, once, and the next start waits for it, as the phones' End", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        var answer = try startAnswer()
        answer["call"] = "call_1"
        try cloud.answer("POST session", 200, answer)
        try cloud.answer("POST /v1/me/voice/end", 200, ["ended": true])
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try dialer.listener.unwrap("the call's session").lineOpened()
        voice.hangUp()
        voice.hangUp()
        for _ in 0..<50 where !cloud.sent.contains(where: { $0.path == "/v1/me/voice/end" }) { await settle() }
        let ends = cloud.sent.filter { $0.path == "/v1/me/voice/end" }
        try expectEqual(ends.map(\.method), ["POST"])
        let body = try (JSONSerialization.jsonObject(with: ends[0].body) as? [String: String]).unwrap("the End's body")
        try expectEqual(body, ["call": "call_1"])
        // The next start comes after that End.
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        let paths = cloud.sent.map(\.path)
        let end = try paths.firstIndex(of: "/v1/me/voice/end").unwrap("the End")
        let second = try paths.lastIndex(where: { $0.hasSuffix("/voice/session") }).unwrap("the second start")
        try expect(end < second, "the End went before the next start")
        try expectEqual(paths.filter { $0.hasSuffix("/voice/session") }.count, 2)
    }),

    Test("a start made while the last End is still on its way waits for it: no call is asked for until tafs cloud took the End", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        var answer = try startAnswer()
        answer["call"] = "call_1"
        try cloud.answer("POST session", 200, answer)
        try cloud.answer("POST /v1/me/voice/end", 200, ["ended": true])
        let held = HoldingEnd(cloud)
        let voice = calls(held, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try dialer.listener.unwrap("the call's session").lineOpened()
        voice.hangUp()
        for _ in 0..<200 where !held.holding { await settle() }
        try expect(held.holding, "the End is on its way")
        let again = Task { @MainActor in await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries") }
        for _ in 0..<10 { await settle() }
        try expectEqual(cloud.sent.filter { $0.path.hasSuffix("/voice/session") }.count, 1)
        held.release()
        await again.value
        try expectEqual(cloud.sent.filter { $0.path.hasSuffix("/voice/session") }.count, 2)
    }),

    Test("signed out while the last End is still on its way: the next start asks tafs cloud for nothing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        var answer = try startAnswer()
        answer["call"] = "call_1"
        try cloud.answer("POST session", 200, answer)
        try cloud.answer("POST /v1/me/voice/end", 200, ["ended": true])
        let held = HoldingEnd(cloud)
        let voice = calls(held, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try dialer.listener.unwrap("the call's session").lineOpened()
        voice.hangUp()
        for _ in 0..<200 where !held.holding { await settle() }
        try expect(held.holding, "the End is on its way")
        let again = Task { @MainActor in await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries") }
        for _ in 0..<10 { await settle() }
        voice.signedOut()
        held.release()
        await again.value
        try expectEqual(cloud.sent.filter { $0.path.hasSuffix("/voice/session") }.count, 1)
        try expect(!voice.busy, "nothing is waiting")
    }),

    Test("a call that ended by itself sends no End when its window closes after, as the iPhone", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        var answer = try startAnswer()
        answer["call"] = "call_1"
        try cloud.answer("POST session", 200, answer)
        try cloud.answer("POST /v1/me/voice/end", 200, ["ended": true])
        let voice = calls(cloud, dialer: dialer)
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        let relay = try dialer.listener.unwrap("the call's session")
        relay.lineOpened()
        relay.lineText(#"{"type":"ended","reason":"time"}"#)
        voice.hangUp()
        for _ in 0..<10 { await settle() }
        try expect(!cloud.sent.contains { $0.path == "/v1/me/voice/end" }, "the relay ended it: no End")
    }),

    Test("no End for a call this Mac didn't open: none after a sign-out, and none for a start that named no call", awaiting: { @MainActor in
        let c = try contract()
        for named in [true, false] {
            let cloud = Cloud(), dialer = Dialer()
            try cloud.answer("GET /v1/me/voice", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
            var answer = try startAnswer()
            answer["call"] = named ? "call_1" : ""
            try cloud.answer("POST session", 200, answer)
            try cloud.answer("POST /v1/me/voice/end", 200, ["ended": true])
            let voice = calls(cloud, dialer: dialer)
            await voice.load()
            await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
            if named {
                // The person signs out mid-call: the next session is another account's.
                try dialer.listener.unwrap("the call's session").lineOpened()
                voice.signedOut()
            } else {
                // A start that names no call isn't openable (`VoiceStart.openable`): nothing opens to end.
                try expect(voice.call == nil, "a start with no call opens nothing")
            }
            voice.hangUp()
            for _ in 0..<10 { await settle() }
            try expect(!cloud.sent.contains { $0.path == "/v1/me/voice/end" }, named ? "no End after a sign-out" : "no End with no call named")
        }
    }),

    Test("consent A comes before the microphone, and Not now asks for nothing", awaiting: { @MainActor in
        let c = try contract()
        let cloud = Cloud(), dialer = Dialer(), asked = MicrophoneAsks()
        try cloud.answer("GET /v1/me/voice", 200, try (c["consent_read"] as Any?).unwrap("consent_read"))
        try cloud.answer("POST /v1/me/voice/consent", 200, try (c["consent_given"] as Any?).unwrap("consent_given"))
        try cloud.answer("POST session", 200, try startAnswer())
        let voice = VoiceCalls(cloud: { CloudClient(transport: cloud, session: session) }, dialer: { dialer }, audio: { Sound() },
                               microphone: { asked.count += 1; return true }, language: { "en-GB" },
                               notifications: NotificationCenter(), workspace: NotificationCenter(),
                               distributed: NotificationCenter(), isActive: { true })
        voice.surfaceShown(taf: "taf_cloud_1")
        await voice.load()
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        try expectEqual(voice.asking, .taf(cloudID: "taf_cloud_1", name: "Inbox summaries"))
        // No microphone prompt before consent A.
        try expectEqual(asked.count, 0)
        voice.notNow()
        // Not now asks for nothing.
        try expectEqual(asked.count, 0)
        try expect(!cloud.sent.contains { $0.path == "/v1/me/voice/consent" || $0.path.hasSuffix("/voice/session") },
                   "and sends nothing")
        await voice.talk(cloudID: "taf_cloud_1", name: "Inbox summaries")
        await voice.allow()
        // The microphone is asked for after the yes.
        try expectEqual(asked.count, 1)
        try expectEqual(dialer.dialed.count, 1)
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
