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
    Test("the voice's note is drawn with its label, and a call's turns are drawn as said, never as the taf's") {
        let views = try String(contentsOfFile: "Sources/App/taf/VoiceViews.swift", encoding: .utf8)
        let note = try views.range(of: "if !state.note.isEmpty {").unwrap("the note's drawing")
        let drawn = String(views[note.upperBound...].prefix(500))
        try expect(drawn.contains("words.line(\"voice.call.note_label\")"), "the label is drawn with the note")
        // Muted, the call window's status says the taf can't hear you, as the iPhone's; the bar keeps "Muted".
        try expect(views.contains("Text(verbatim: muted ? words.line(\"voice.call.muted_cant_hear\") : state.stateWords(words))"), "the window's muted status")
        try expect(views.contains("let status = voice.muted ? words.line(\"voice.call.muted\") : call.state.stateWords(words)"), "the bar's muted status")
        try expect(views.contains("words.line(\"voice.turn.voice\") + \" · \" + words.line(\"voice.turn.said_in_call\")"), "the voice is named, never the taf")
        let chat = try String(contentsOfFile: "Sources/App/coach/CoachView.swift", encoding: .utf8)
        try expect(chat.contains("if message.spoken {\n                    // A call's turn"), "a turn is drawn before the person's and the taf's cases")
        try expect(chat.contains("spoken: !isCoach"), "only a taf's own chat asks for turns")
        // Talk floats over the chat's foot, never in the box's row, with room under the last message (the mockup's 72 px).
        let composer = try chat.range(of: "@ViewBuilder private var composer: some View {").unwrap("the composer")
        let box = String(chat[composer.upperBound...].prefix(2500))
        try expect(!box.contains("TalkSlot("), "Talk isn't in the box's row")
        try expect(chat.contains(".overlay(alignment: .bottomTrailing) {\n            if let talk, !model.isCoach { TalkSlot(target: talk)"), "Talk floats over the chat")
        try expect(chat.contains("Color.clear.frame(height: talkRoom)\n                // The thread's end: where the ↓ goes, and whether it shows.\n                Color.clear.frame(height: 1).id(Self.threadEnd)")
                   && !chat.contains(".padding(.bottom, talkRoom)") && chat.contains("static let talkRoom: CGFloat = 72"), "the last message scrolls clear of it, by the mockup's 72")
        // The call made small: the window is off while small and never hangs up for it; the bar shows over its own taf's
        // chat; Talk is hidden and the box's mic dimmed while a call is on; each send reads the chat again.
        try expect(views.contains("Binding(get: { voice.call != nil && !voice.small },"), "the window off while small")
        try expect(views.contains("set: { shown in if !shown, !voice.small { voice.hangUp(); voice.close() } }"), "made small isn't a hang-up")
        try expect(views.contains("if voice.small, let call = voice.call, call.cloudID == cloudID, !call.state.over {"), "the bar on its own taf's chat")
        try expect(views.contains("if voice.talkable, voice.call == nil { TalkButton("), "Talk hidden during a call")
        try expect(views.contains("Button { voice.makeSmall(true) } label: {"), "the chevron")
        try expect(chat.contains("if let talk, !model.isCoach { VoiceCallBar(voice: talk.voice, cloudID: talk.cloudID) }"), "the bar over the chat")
        try expect(chat.contains("if let voice = talk?.voice, !model.isCoach { CallHoldsMic(voice: voice) { mic } } else { mic }"), "the mic gated")
        try expect(chat.contains(".onReceive(talk?.voice.$sent.eraseToAnyPublisher()"), "each send reads the chat")
        // The box sits below the conversation, never as a bottom inset over it, which a scroll to the end ignores on macOS 12.
        try expect(chat.contains("        composer\n        }") && !chat.contains(".safeAreaInset(edge: .bottom"), "the box below the chat")
        // Talk's face is the Calling face, never the taf's state. It floats, and the call draws its still inside Calling's
        // rings, unless tafs cloud serves `rich`: then both bodies move by themselves (the shared body motion).
        try expect(views.contains("MovingMascot(state: .calling, face: CGFloat(MascotTiming.buttonFace))"), "Talk moves the Calling body with rich")
        try expect(views.contains("MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame))"), "so does the call, with its rings")
        try expect(views.components(separatedBy: "if ServedLook.motion == .rich {").count == 3, "both only with rich")
        try expect(views.contains(".offset(y: floating && !reduceMotion ? -3 : 0)"), "otherwise Talk's face floats")
        try expect(views.contains("MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame), stillBody: true)"),
                   "and the call draws its still, with Calling's rings")
        let parts = try String(contentsOfFile: "Sources/App/base/Components.swift", encoding: .utf8)
        try expect(parts.contains("            if stillBody {\n                if let frozenAt {\n                    ringed(frozenAt)\n                } else if !reduceMotion {"),
                   "the still's rings move, never under Reduce Motion")
        let needsYou = try String(contentsOfFile: "Sources/App/approvals/NeedsYou.swift", encoding: .utf8)
        try expect(needsYou.contains("if let motion = page.mascotMotion { ServedLook.motion = motion }"), "Home's look is kept")
        try expect(try String(contentsOfFile: "Sources/App/base/ServedLook.swift", encoding: .utf8).contains("static var motion: MascotMotion = .simple"),
                   "simple until the first read")
        // In the mockup's round face, as on the iPhone: the panel's circle, its line and its shadow.
        for face in [".frame(width: CGFloat(MascotTiming.buttonFrame), height: CGFloat(MascotTiming.buttonFrame))\n                .background(Circle().fill(Theme.panel))",
                     ".overlay(Circle().stroke(Theme.line))", ".clipShape(Circle())", ".shadow(color: .black.opacity(0.12), radius: 6, y: 4)"] {
            try expect(views.contains(face), "Talk's round face: \(face)")
        }
        let build = try String(contentsOfFile: "scripts/build.sh", encoding: .utf8)
        try expect(build.contains("cp \"$calling\" \"$APP/Contents/Resources/mascot-calling.png\""), "the app bundles it")
        let shared = try String(contentsOfFile: "scripts/shared.sh", encoding: .utf8)
        try expect(shared.contains("ios/Tafs/Assets.xcassets/mascot-calling.imageset"), "the pin's copy fetches it")
        try expect(FileManager.default.fileExists(atPath: ".shared/ios/Tafs/Assets.xcassets/mascot-calling.imageset/mascot-calling.png"), "it's at the pin")
        try expect(build.contains("cp \"$body\" \"$APP/Contents/Resources/mascot-body-$state.png\""), "the app bundles the body stills")
        try expect(shared.contains(" docs/brand/mascot/body"), "the pin's copy fetches them")
        for state in MascotState.allCases {
            try expect(FileManager.default.fileExists(atPath: ".shared/docs/brand/mascot/body/\(state.rawValue).png"), "\(state.rawValue)'s body is at the pin")
        }
        // The lines are in the shared words at the pin (read as JSON: this part builds on Linux too).
        let voice = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: ".shared/app/strings/en/voice.json"))) as? [String: Any]
        for key in ["voice.call.note_label", "voice.turn.voice", "voice.turn.said_in_call"] {
            try expect((voice?[key] as? String)?.isEmpty == false, key)
        }
    },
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
