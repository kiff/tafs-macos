import Foundation

// One voice call on the Mac, as the iPhone's VoiceCallTests check theirs: the hello goes first, then the microphone; a
// message the contract doesn't name ends the call; a socket that fails before it opens is dialled once more; a hello
// that doesn't go, or a microphone that won't start, ends it; only whole frames play; and a hang-up is sent once.

@MainActor private final class Line: VoiceLine {
    var texts: [String] = []
    var frames: [Data] = []
    var closed = false
    /// Sends that fail, by their message: the line answers `failed` for them, as a socket whose send errored.
    var failing: Set<String> = []
    func text(_ message: String, failed: (@MainActor @Sendable () -> Void)?) {
        texts.append(message)
        if failing.contains(where: { message.contains($0) }) { failed?() }
    }
    func audio(_ pcm: Data) { frames.append(pcm) }
    func close() { closed = true }
    func sendCounts() -> (sent: Int, failed: Int) { (frames.count, 1) }
}

@MainActor private final class Dialer: VoiceDialer {
    let line = Line()
    var dialed: [URL] = []
    func dial(_ url: URL, listener: VoiceLineListener) -> VoiceLine {
        dialed.append(url)
        return line
    }
}

@MainActor private final class Sound: VoiceAudio {
    var micAllowed = true
    var micOn = false
    var played: [Data] = []
    var flushed = 0
    var stopped = 0
    func startMic(_ onPCM: @escaping @Sendable (Data) -> Void) -> Bool { micOn = micAllowed; return micAllowed }
    func play(_ pcm: Data) { played.append(pcm) }
    func flush() { flushed += 1 }
    func stop() { micOn = false; stopped += 1 }
    var counts = VoiceRelay.MicCounts()
    func micCounts() -> VoiceRelay.MicCounts { counts }
}

private let start = VoiceStart(call: "call_1", url: "wss://voice.test/v1/call", ticket: "tkt_secret", voiceSession: "vs_secret",
                               maxSeconds: 600, dayLeftSeconds: 1800, includedSecondsLeft: 600, creditsPerMinute: 20)

let tafVoiceSessionTests: [Test] = [
    Test("mic.peak is what went to the relay: a muted call's loud microphone never shows in it", awaiting: { @MainActor in
        func level(_ v: Int16) -> Data {
            var data = Data()
            for _ in 0..<480 { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
            return data
        }
        let dialer = Dialer(), sound = Sound()
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.open()
        session.lineOpened()
        session.recorded(level(1_000))
        try expectEqual(session.counted().peak, 1_000)
        session.mute(true)
        session.recorded(level(20_000))
        // Loud while muted: nothing of it was sent.
        try expectEqual(session.counted().peak, 1_000)
        session.mute(false)
        session.recorded(level(3_000))
        try expectEqual(session.counted().peak, 3_000)
    }),

    Test("Mute tells the relay only after the hello, a mute made while connecting goes right after it, and muted the microphone sends silence", awaiting: { @MainActor in
        let dialer = Dialer(), sound = Sound()
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.open()
        session.mute(true)
        try expect(dialer.line.texts.isEmpty, "nothing before the hello")
        session.lineOpened()
        try expectEqual(dialer.line.texts.count, 2)
        try expect(dialer.line.texts[0].contains(#""type":"hello""#), "the hello first")
        try expectEqual(dialer.line.texts[1], #"{"on":true,"type":"mute"}"#)
        let pcm = Data((0..<960).map { UInt8($0 % 251) })
        session.recorded(pcm)
        try expectEqual(dialer.line.frames.last, Data(count: 960))
        session.mute(true)
        try expectEqual(dialer.line.texts.count, 2)
        session.mute(false)
        try expectEqual(dialer.line.texts.last, #"{"on":false,"type":"mute"}"#)
        session.recorded(pcm)
        try expectEqual(dialer.line.frames.last, pcm)
        session.hangUp()
        let afterEnd = dialer.line.texts.count
        session.mute(true)
        try expectEqual(dialer.line.texts.count, afterEnd)
        // The same message as the iPhone's sorted keys write it.
        let read = try JSONSerialization.jsonObject(with: Data(VoiceRelay.mute(true).utf8)) as? [String: Any]
        try expectEqual(read?["type"] as? String, "mute")
        try expectEqual(read?["on"] as? Bool, true)
    }),
    Test("an open call sends its microphone's and socket's counts every few seconds as numbers only, until it ends", awaiting: { @MainActor in
        let dialer = Dialer(), sound = Sound()
        sound.counts = VoiceRelay.MicCounts(buffers: 50, converted: 48, failed: 2, bytes: 98_304, channels: 9, rate: 48_000,
                                            processed: 0, peak: 9_999)
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.micEvery = 20_000_000
        session.open()
        try await Task.sleep(nanoseconds: 80_000_000)
        try expect(!dialer.line.texts.contains { $0.contains(#""type":"mic""#) }, "nothing before the microphone runs")
        session.lineOpened()
        // One frame sent at 1,234: `peak` is what went to the relay, not the 9,999 the microphone's tap heard.
        var sent = Data()
        for _ in 0..<480 { withUnsafeBytes(of: Int16(1_234).littleEndian) { sent.append(contentsOf: $0) } }
        session.recorded(sent)
        dialer.line.frames = [Data(count: 960), Data(count: 960)]
        try await Task.sleep(nanoseconds: 150_000_000)
        let mic = try (dialer.line.texts.last { $0.contains(#""type":"mic""#) }).unwrapped("a mic message")
        let read = try (JSONSerialization.jsonObject(with: Data(mic.utf8)) as? [String: Any]).unwrapped("the mic message's fields")
        try expectEqual(Set(read.keys), ["type", "buffers", "converted", "failed", "bytes", "channels", "rate", "sent", "send_failed",
                                         "processed", "peak"])
        let numbers = ["buffers": 50, "converted": 48, "failed": 2, "bytes": 98_304, "channels": 9, "rate": 48_000, "sent": 2,
                       "send_failed": 1, "processed": 0, "peak": 1_234]
        for (key, want) in numbers { try expect(read[key] as? Int == want, "\(key): \(read[key] ?? "none")") }
        session.lineText(#"{"type":"ended","reason":"quiet"}"#)
        let atEnd = dialer.line.texts.count
        try await Task.sleep(nanoseconds: 80_000_000)
        try expectEqual(dialer.line.texts.count, atEnd)
        let clamped = VoiceRelay.mic(VoiceRelay.MicCounts(buffers: -4, bytes: Int.max))
        try expect(clamped.contains(#""buffers":0"#) && clamped.contains(#""bytes":2147483647"#), clamped)
    }),

    Test("the microphone's counts say when it heard nothing at all: no buffer converted, or only exact zeros", awaiting: { @MainActor in
        func pcm(_ samples: [Int16]) -> Data { samples.withUnsafeBytes { Data($0) } }
        try expectEqual(VoiceMicCounts.peak(pcm([0, 3, -120, 7])), 120)
        try expectEqual(VoiceMicCounts.peak(pcm([.min])), 32768)
        try expectEqual(VoiceMicCounts.peak(Data()), 0)
        let none = VoiceMicCounts()
        try expect(none.heardNothing, "no buffer")
        none.buffer(nil)
        try expect(none.heardNothing, "nothing converted")
        let zeros = VoiceMicCounts()
        for _ in 0..<70 { zeros.buffer(pcm(Array(repeating: 0, count: 480))) }
        try expect(zeros.heardNothing, "seconds of exact zeros")
        let room = VoiceMicCounts()
        room.input(channels: 9, rate: 48_000)
        room.buffer(pcm(Array(repeating: 0, count: 479) + [2]))
        try expect(!room.heardNothing, "a room's faintest sound is something")
        try expectEqual(room.counted(processed: true), VoiceRelay.MicCounts(buffers: 1, converted: 1, failed: 0, bytes: 960, channels: 9,
                                                                             rate: 48_000, processed: 1, peak: 2))
    }),

    Test("the hello goes first, then the microphone, and a message the contract doesn't name ends the call", awaiting: { @MainActor in
        let dialer = Dialer(), sound = Sound()
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.open()
        try expectEqual(dialer.dialed.first?.absoluteString, "wss://voice.test/v1/call")
        try expect(!sound.micOn, "no microphone before the socket opens")
        session.lineOpened()
        let hello = try JSONSerialization.jsonObject(with: Data((dialer.line.texts.first ?? "").utf8)) as? [String: String]
        try expectEqual(hello, ["type": "hello", "ticket": "tkt_secret", "voice_session": "vs_secret"])
        try expect(sound.micOn, "the microphone after the hello")
        session.lineText(#"{"type":"state","state":"listening"}"#)
        try expectEqual(session.state.phase, .open)
        session.lineText(#"{"type":"surprise"}"#)
        try expect(session.over, "an unknown message ends it")
        try expect(dialer.line.closed, "the socket closes")
        try expect(!sound.micOn, "the microphone stops")
    }),

    Test("a socket that fails before it opens is dialled once more, a second later; once open, a failure ends it", awaiting: { @MainActor in
        let dialer = Dialer()
        let session = VoiceSession(start: start, dialer: dialer, audio: Sound())
        session.open()
        session.lineGone()
        try expect(!session.over, "the relay may be waking: one redial")
        try expectEqual(dialer.dialed.count, 1)
        try await Task.sleep(nanoseconds: VoiceRelay.redialAfter + 300_000_000)
        try expectEqual(dialer.dialed.count, 2)
        session.lineGone()
        try expect(session.over, "a second failure before it opens ends it")
        let open = Dialer()
        let call = VoiceSession(start: start, dialer: open, audio: Sound())
        call.open()
        call.lineOpened()
        call.lineGone()
        try expect(call.over, "opened, then gone: no redial")
        try expectEqual(open.dialed.count, 1)
        try expectEqual(VoiceRelay.connectWithin, 30)
    }),

    Test("a hello that doesn't go ends the call before the microphone; a microphone that won't start hangs up", awaiting: { @MainActor in
        let dialer = Dialer(), sound = Sound()
        dialer.line.failing = ["hello"]
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.open()
        session.lineOpened()
        try expect(session.over && !sound.micOn && dialer.line.closed, "no microphone without the hello")
        let other = Dialer(), deaf = Sound()
        deaf.micAllowed = false
        let refused = VoiceSession(start: start, dialer: other, audio: deaf)
        refused.open()
        refused.lineOpened()
        try expectEqual(refused.state.phase, .micRefused)
        try expectEqual(other.line.texts.last, VoiceRelay.hangup)
        try expect(other.line.closed, "closed")
    }),

    Test("only whole frames are played, a flush stops the voice, and recorded sound goes in frames only while open", awaiting: { @MainActor in
        let dialer = Dialer(), sound = Sound()
        let session = VoiceSession(start: start, dialer: dialer, audio: sound)
        session.open()
        session.recorded(Data(count: 480))
        try expect(dialer.line.frames.isEmpty, "nothing goes before the socket opens")
        session.lineOpened()
        session.lineAudio(Data(count: 3))
        session.lineAudio(Data(count: VoiceRelay.maxFrameBytes + 2))
        session.lineAudio(Data(count: 480))
        try expectEqual(sound.played.map(\.count), [480])
        session.lineText(#"{"type":"flush"}"#)
        try expectEqual(sound.flushed, 1)
        session.recorded(Data(count: VoiceRelay.maxFrameBytes + 3))
        try expectEqual(dialer.line.frames.map(\.count), [VoiceRelay.maxFrameBytes, 2])
    }),

    Test("the relay's end says why, and hanging up sends hangup once, never after the relay ended it", awaiting: { @MainActor in
        let words = try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings"))
        let dialer = Dialer()
        let session = VoiceSession(start: start, dialer: dialer, audio: Sound())
        session.open()
        session.lineOpened()
        session.lineText(#"{"type":"ended","reason":"credits"}"#)
        try expectEqual(session.state.phase, .ended)
        try expectEqual(session.state.stateWords(words), words.line("voice.call.ended_credits", [:]))
        session.hangUp()
        try expect(!dialer.line.texts.contains(VoiceRelay.hangup), "a call the relay ended isn't hung up again")
        let other = Dialer()
        let open = VoiceSession(start: start, dialer: other, audio: Sound())
        open.open()
        open.lineOpened()
        open.hangUp()
        open.hangUp()
        try expectEqual(other.line.texts.filter { $0 == VoiceRelay.hangup }.count, 1)
        try expectEqual(open.state.stateWords(words), words.line("voice.call.ended", [:]))
    }),

    Test("the call keeps About voice behind consent A's check, its sheet only reads, and Talk and the call are at MascotTiming's sizes (sources)") {
        let views = try String(contentsOf: URL(fileURLWithPath: "Sources/App/taf/VoiceViews.swift"), encoding: .utf8)
        func body(_ name: String) throws -> String {
            guard let start = views.range(of: "struct \(name): View {") else { throw Failure(description: "no \(name)") }
            let rest = views[start.upperBound...]
            return String(rest[..<(rest.range(of: "\n}\n")?.lowerBound ?? rest.endIndex)])
        }
        // The sizes come from MascotTiming, the iPhone's numbers, never a literal.
        try expectEqual(MascotTiming.buttonFrame, 56)
        try expectEqual(MascotTiming.callFrame, 220)
        // Talk's face at buttonFace (46) inside its round plate at buttonFrame (56), the mockup's `.talk .face`.
        try expect(try body("TalkButton").contains("MovingMascot(state: .calling, face: CGFloat(MascotTiming.buttonFace))"), "Talk's face at buttonFace")
        try expect(!(try body("TalkButton")).contains("rings:"), "Talk has no rings")
        try expect(try body("TalkButton").contains(".frame(width: CGFloat(MascotTiming.buttonFrame), height: CGFloat(MascotTiming.buttonFrame))"),
                   "its plate at buttonFrame")
        try expect(try body("VoiceCallScreen").contains("MovingMascot(state: .calling, face: CGFloat(MascotTiming.callFace), rings: CGFloat(MascotTiming.callFrame))"), "the call's face at callFace, Calling's rings at callFrame")
        try expect(try body("VoiceCallScreen").contains(".frame(width: CGFloat(MascotTiming.callFrame), height: CGFloat(MascotTiming.callFrame))"), "in callFrame")
        for name in ["TalkButton", "VoiceCallScreen"] {
            try expect(try body(name).range(of: #"Mascot\(size: [0-9]"#, options: .regularExpression) == nil, "\(name): no literal size")
        }
        // About voice, once, and only inside consent A's check.
        let call = try body("VoiceCallScreen")
        try expectEqual(call.components(separatedBy: #"words.line("voice.call.about")"#).count, 2)
        guard let gate = call.range(of: "if voice.read?.drawable(sha256: VoiceCalls.sha256) == true {"),
              let about = call.range(of: #"words.line("voice.call.about")"#),
              let end = call.range(of: #"words.line("voice.call.end_call")"#) else { throw Failure(description: "the call's About voice") }
        try expect(gate.upperBound <= about.lowerBound && about.upperBound <= end.lowerBound, "About voice inside the check, before End call")
        // Inside the check's own block: from its opening brace to About voice, the braces never close it.
        var depth = 1
        for character in call[gate.upperBound..<about.lowerBound] {
            if character == "{" { depth += 1 } else if character == "}" { depth -= 1 }
            try expect(depth > 0, "About voice inside consent A's check, not after it")
        }
        try expect(call.contains("VoiceAboutSheet(voice: voice)"), "it opens the sheet")
        // The sheet shows consent A's words and Done, and asks or sends nothing.
        // Its code only: a line comment never counts as code.
        let sheet = try body("VoiceAboutSheet").components(separatedBy: "\n").map { line in
            line.range(of: "//").map { String(line[..<$0.lowerBound]) } ?? line
        }.joined(separator: "\n")
        for shown in ["read.words.title", "read.words.body", #"words.line("common.done")"#, "read.drawable(sha256: VoiceCalls.sha256)"] {
            try expect(sheet.contains(shown), "the sheet: \(shown)")
        }
        for acting in ["allow(", "giveVoiceConsent", "withdraw", "talk(", "Task {", "askFromAccount", "hangUp(", "stop(", "close(", "end("] {
            try expect(!sheet.contains(acting), "the sheet acts: \(acting)")
        }
        // One button, Done's, and Esc closes the sheet alone.
        // Any form: Button(…), Button { … } label:, Button\n{.
        let buttons = try NSRegularExpression(pattern: "\\bButton\\s*[({]")
        try expectEqual(buttons.numberOfMatches(in: sheet, range: NSRange(sheet.startIndex..., in: sheet)), 1)
        try expect(sheet.contains(".keyboardShortcut(.cancelAction)"), "Done is the sheet's Esc")
    },
    Test("a start that isn't whole is never dialled") {
        // Checked off the main actor through the start itself: `open` ends a start that isn't `openable` before dialling.
        var plain = start
        plain.url = "ws://voice.test/v1/call"
        try expect(!plain.openable, "wss:// only")
    },
]

private extension Optional {
    func unwrapped(_ what: String) throws -> Wrapped {
        guard let value = self else { throw Failure(description: "missing: \(what)") }
        return value
    }
}
