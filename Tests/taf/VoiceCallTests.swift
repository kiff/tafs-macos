import Foundation

// A voice call on the Mac, against the contracts every app reads (kiff/tafs contracts/voice-call.json and
// voice-call-socket.json, at the pin), as the iPhone's VoiceCallTests: consent A drawn only whole and hashed, the start's
// credentials never printed, every relay message read, and the screen's words from the app's own lines.

private func contract(_ name: String) throws -> [String: Any] {
    let data = try Data(contentsOf: URL(fileURLWithPath: ".shared/contracts/\(name).json"))
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any], let answer = root["answer"] as? [String: Any] else {
        throw Failure(description: "contracts/\(name).json has no answer")
    }
    return answer
}

private func json(_ object: Any) throws -> Data { try JSONSerialization.data(withJSONObject: object) }

private func english() throws -> Words { try Words(language: "en", folder: URL(fileURLWithPath: ".shared/app/strings")) }

private let start = VoiceStart(call: "call_1", url: "wss://voice.test/v1/call", ticket: "tkt_secret", voiceSession: "vs_secret",
                               maxSeconds: 600, dayLeftSeconds: 1800, includedSecondsLeft: 600, creditsPerMinute: 20)

let tafVoiceCallTests: [Test] = [
    Test("contracts/voice-call.json: consent A is drawn whole and hashed; a changed word or an older version isn't") {
        let c = try contract("voice-call")
        guard let readPart = c["consent_read"], let givenPart = c["consent_given"] else { throw Failure(description: "consent parts") }
        let read = try JSONDecoder().decode(VoiceConsentRead.self, from: try json(readPart))
        try expect(read.on, "calls are on")
        try expect(!read.given, "not given yet")
        try expect(read.drawable(sha256: testSHA256), "the contract's words hash to their own sha256")
        var changed = read
        changed.words.body += " "
        try expect(!changed.drawable(sha256: testSHA256), "words that aren't the hashed ones are never drawn")
        var older = read
        older.words.version = "2026-01-01"
        try expect(!older.drawable(sha256: testSHA256), "words for another version than the one in force are never drawn")
        var missing = read
        missing.words.notNow = ""
        try expect(!missing.drawable(sha256: testSHA256), "a consent without Not now is never drawn")
        let given = try JSONDecoder().decode(VoiceConsentRead.self, from: try json(givenPart))
        try expect(given.given, "given for the version in force")
    },

    Test("contracts/voice-call.json: the start opens on wss:// only, and its ticket and session are never printed") {
        guard let startPart = (try contract("voice-call")["start"] as? [String: Any])?["answer"] else { throw Failure(description: "start") }
        var read = try JSONDecoder().decode(VoiceStart.self, from: try json(startPart))
        read.url = "wss://voice.example.test"
        try expect(read.openable, "a whole start opens")
        try expect(!read.description.contains(read.ticket), "the ticket isn't printed")
        try expect(!read.description.contains(read.voiceSession), "the session isn't printed")
        var plain = read
        plain.url = "ws://voice.example.test"
        try expect(!plain.openable, "wss:// only")
        var noTicket = read
        noTicket.ticket = ""
        try expect(!noTicket.openable, "no ticket, no call")
    },

    Test("the call's minutes: included minutes rounded down while a whole one is left, else the credits a minute, else nothing") {
        let words = try english()
        try expectEqual(VoiceCallState.of(start).minutesLine(words), "Included minutes left this month: 10")
        var credits = start
        credits.includedSecondsLeft = 59
        try expectEqual(VoiceCallState.of(credits).minutesLine(words), "This call uses credits: 20 a minute.")
        var old = start
        (old.includedSecondsLeft, old.creditsPerMinute) = (nil, nil)
        try expectEqual(VoiceCallState.of(old).minutesLine(words), nil)
        var blank = start
        blank.languageLine = "  "
        try expectEqual(VoiceCallState.of(blank).languageLine, nil)
    },

    Test("contracts/voice-call-socket.json: every message from the relay is read, and the app sends hello, stop and hangup") {
        let socket = try contract("voice-call-socket")
        guard let fromRelay = socket["from_relay"] as? [[String: Any]], let fromApp = socket["from_app"] as? [[String: Any]] else {
            throw Failure(description: "the socket contract's messages")
        }
        for message in fromRelay {
            let text = String(decoding: try json(message), as: UTF8.self)
            try expect(VoiceRelay.read(text) != nil, text)
        }
        // What the Mac sends is the contract's; a newer app may send more (the iPhone's nudge answers, keep_going and
        // reminders_off), so it's a subset, as the iPad's test reads it. Its hello stays the three keys below: no `reads`.
        let types = Set(fromApp.compactMap { $0["type"] as? String })
        try expect(Set(["hello", "stop", "hangup", "mute"]).isSubset(of: types), "\(types)")
        try expectEqual(VoiceRelay.read(#"{"type":"state","state":"sending","window_ms":2500}"#), .state("sending", windowMs: 2500))
        try expectEqual(VoiceRelay.read(#"{"type":"no_such"}"#), nil)
        try expectEqual(VoiceRelay.read(#"{"type":"held"}"#), nil)
        try expectEqual(VoiceRelay.read("not json"), nil)
        let hello = try JSONSerialization.jsonObject(with: Data(VoiceRelay.hello(start).utf8)) as? [String: String]
        try expectEqual(hello, ["type": "hello", "ticket": "tkt_secret", "voice_session": "vs_secret"])
    },

    Test("recorded sound goes in even frames of at most 16 KB, and only whole frames are played") {
        try expectEqual(VoiceRelay.frames(Data(count: VoiceRelay.maxFrameBytes * 2 + 3)).map(\.count), [VoiceRelay.maxFrameBytes, VoiceRelay.maxFrameBytes, 2])
        try expect(VoiceRelay.frames(Data(count: 1)).isEmpty, "a lone byte isn't a sample")
        try expect(!VoiceRelay.playable(Data(count: 3)), "odd")
        try expect(!VoiceRelay.playable(Data(count: VoiceRelay.maxFrameBytes + 2)), "too long")
        try expect(VoiceRelay.playable(Data(count: 480)), "whole")
    },

    Test("the screen keeps what the relay said and says why the call ended, in the app's words") {
        let words = try english()
        var s = VoiceCallState.of(start)
        try expectEqual(s.stateWords(words), "Connecting…")
        s = s.on(.state("listening", windowMs: 0))
        try expectEqual(s.phase, .open)
        try expectEqual(s.stateWords(words), "Listening…")
        s = s.on(.words(turn: "t1", text: "Find a cable")).on(.sent(message: "m1", text: "Find a cable"))
        try expectEqual(s.sent, ["Find a cable"])
        try expectEqual(s.heard, "")
        s = s.on(.held("card_1"))
        try expectEqual(s.held, ["card_1"])
        let credits = s.on(.ended("credits"))
        try expect(credits.over, "ended")
        try expectEqual(credits.stateWords(words), "The call ended: your voice minutes and credits ran out.")
        try expectEqual(VoiceCallState.endedWords("day", words), "No voice minutes left today.")
        try expectEqual(VoiceCallState.endedWords("hangup", words), "The call ended.")
    },
]
