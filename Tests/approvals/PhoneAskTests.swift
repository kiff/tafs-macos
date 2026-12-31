import Foundation

/// A phone that answers as a test says: the reads it gives in turn (then no answer), what was cancelled, whether the screen
/// that asked is still there, and the sends. Its clock moves only when the ask waits.
private final class Phone: @unchecked Sendable {
    var now = Date(timeIntervalSince1970: 1_797_969_600) // 2026-12-22T20:00:00Z
    var reads: [AskChecked] = []
    var cancelled: [String] = []
    var here = true
    var sends = 0
    var duringSend: (@MainActor () async -> Void)?

    static func an(_ status: AskStatus, phone: String? = nil) -> Asked {
        Asked(id: "ask_1", status: status, expiresAt: "2026-12-22T20:05:00Z", phoneName: phone)
    }

    static let asked = AskSent.asked(an(.open, phone: "Pixel"))

    @MainActor
    func ask(_ sent: AskSent, cancel: AskChecked? = nil, wait: (@MainActor (TimeInterval) async throws -> Void)? = nil) -> PhoneAsk {
        PhoneAsk(calls: PhoneAsk.Calls(
            send: { [self] in
                sends += 1
                await duringSend?()
                return sent
            },
            check: { [self] _ in reads.isEmpty ? .unexpected : reads.removeFirst() },
            cancel: { [self] asked in
                cancelled.append(asked.id)
                return cancel ?? .now(Phone.an(.cancelled))
            }),
            still: { [self] in here }, now: { [self] in now },
            wait: wait ?? { [self] t in now = now.addingTimeInterval(t) })
    }
}

/// One way to ask the phone, for every screen (tafs-windows' `PhoneAskTests`, one by one).
let approvalsPhoneAskTests: [Test] = [
    Test("an ask is read until the phone signs it, and keeps the phone's name", awaiting: { @MainActor in
        let phone = Phone()
        phone.reads = [.now(Phone.an(.open)), .unexpected, .now(Phone.an(.done))]
        let ask = phone.ask(Phone.asked)
        let outcome = await ask.ask()
        try expectEqual(outcome, .approved)
        try expectEqual(ask.state?.asked?.status, .done)
        try expectEqual(ask.state?.asked?.phoneName, "Pixel")
        try expect(!ask.waits, "nothing waits once it's over")
    }),
    Test("an ask the phone didn't sign is never approved: declined, expired, or closed as changed", awaiting: { @MainActor in
        let cases: [(AskStatus, PhoneAsk.Outcome)] = [(.declined, .declined), (.expired, .expired), (.stale, .declined), (.ended, .expired)]
        for (status, want) in cases {
            let phone = Phone()
            phone.reads = [.now(Phone.an(status))]
            let ask = phone.ask(Phone.asked)
            let outcome = await ask.ask()
            try expectEqual(outcome, want)
            try expectEqual(ask.state?.asked?.status, status)
        }
    }),
    // Reads that never answer, or a word this app doesn't know, end the wait at the ask's end, never as approved.
    Test("read as still open by KIFF, the wait ends after the ask's end, as no answer", awaiting: { @MainActor in
        let phone = Phone()
        // KIFF answers every read, in a word this app doesn't know and then as open: no answer, never approved.
        phone.reads = [.now(Phone.an(.notKnown))] + Array(repeating: .now(Phone.an(.open)), count: 200)
        let began = phone.now
        let ask = phone.ask(Phone.asked)
        let outcome = await ask.ask()
        try expectEqual(outcome, .expired)
        let waited = phone.now.timeIntervalSince(began)
        try expect(waited >= 5 * 60 && waited <= 6 * 60, "waited \(waited) s")
        try expect(!ask.waits, "the wait is over")
        try expectEqual(ask.state?.shown, .noAnswer)
    }),
    Test("an end far off is never waited on past the longest an ask lasts", awaiting: { @MainActor in
        let phone = Phone()
        phone.reads = Array(repeating: .now(Asked(id: "ask_1", status: .open, expiresAt: "2026-12-23T20:00:00Z")), count: 200)
        let began = phone.now
        let ask = phone.ask(.asked(Asked(id: "ask_1", status: .open, expiresAt: "2026-12-23T20:00:00Z")))
        let outcome = await ask.ask()
        try expectEqual(outcome, .expired)
        try expect(phone.now.timeIntervalSince(began) <= 6 * 60, "never a day")
    }),
    Test("a second tap sends nothing while one waits", awaiting: { @MainActor in
        let phone = Phone()
        var second: PhoneAsk.Outcome?
        var ask: PhoneAsk?
        phone.duringSend = { if phone.sends == 1, let ask { second = await ask.ask() } }
        phone.reads = [.now(Phone.an(.done))]
        ask = phone.ask(Phone.asked)
        let outcome = await ask?.ask()
        try expectEqual(outcome, .approved)
        try expectEqual(second, .stopped)
        try expectEqual(phone.sends, 1)
    }),
    Test("an ask whose screen went while it was sent is cancelled at once", awaiting: { @MainActor in
        let phone = Phone()
        phone.duringSend = { phone.here = false }
        let ask = phone.ask(Phone.asked)
        let outcome = await ask.ask()
        try expectEqual(outcome, .stopped)
        try expectEqual(phone.cancelled, ["ask_1"])
    }),
    // Signed on the phone first: the cancel is refused, and the read says so.
    Test("Cancel ends it only on KIFF's word", awaiting: { @MainActor in
        let phone = Phone()
        phone.reads = [.now(Phone.an(.done)), .now(Phone.an(.done))]
        var ask: PhoneAsk?
        ask = phone.ask(Phone.asked, cancel: .unexpected, wait: { _ in await ask?.cancel() })
        let outcome = await ask?.ask()
        try expectEqual(outcome, .approved)
        try expectEqual(ask?.state?.asked?.status, .done)
    }),
    Test("what KIFF refused is kept for the screen, and a sign-out leaves nothing", awaiting: { @MainActor in
        let refused = Phone().ask(.refused(.noPhoneToAsk))
        let outcome = await refused.ask()
        try expectEqual(outcome, .refused(.noPhoneToAsk, phoneName: nil))
        try expectEqual(refused.state?.refused.map(SignDoor.after), .addPhone)
        let ended = Phone().ask(.signedOut)
        let out = await ended.ask()
        try expectEqual(out, .stopped)
        try expect(ended.state == nil, "nothing kept")
        // Signed out while it waits: nothing kept either.
        let phone = Phone()
        phone.reads = [.signedOut]
        let waiting = phone.ask(Phone.asked)
        let gone = await waiting.ask()
        try expectEqual(gone, .stopped)
        try expect(waiting.state == nil, "nothing kept once KIFF says the session ended")
    }),
    Test("cancelled here, the screen asks as before the ask", awaiting: { @MainActor in
        let phone = Phone()
        phone.reads = [.now(Phone.an(.open)), .now(Phone.an(.open))]
        var ask: PhoneAsk?
        ask = phone.ask(Phone.asked, wait: { _ in await ask?.cancel() })
        let outcome = await ask?.ask()
        try expectEqual(outcome, .cancelled)
        try expectEqual(ask?.state?.shown, .cancelled)
        try expect(ask.map { HeldAsk.asksAgain($0.state?.shown ?? .noAnswer) } == true, "the first button again")
    }),
    Test("nothing to ask for sends nothing, and the screen is as it was", awaiting: { @MainActor in
        let phone = Phone()
        let ask = phone.ask(.notAsked)
        let outcome = await ask.ask()
        try expectEqual(outcome, .stopped)
        try expect(ask.state == nil && !ask.waits, "as before")
    }),
    Test("an ask whose end couldn't be read is said so, never as no answer, and the next tap reads it again and sends nothing", awaiting: { @MainActor in
        // tafs-windows' An_ask_whose_end_couldnt_be_read_is_read_again_and_never_sent_twice: no read gets through.
        let phone = Phone()
        let ask = phone.ask(Phone.asked)
        let first = await ask.ask()
        try expect(first == .unread, "past its end with every read unanswered")
        try expect(ask.state?.shown == .notRead && ask.unread, "said as not read")
        try expectEqual(HeldAsk.line(.notRead, device: "Pixel")?.key, "needs_you.request_not_read")
        try expect(HeldAsk.asksAgain(.notRead), "Check again stands")
        // Still nothing: it stays not read, and no second ask is sent.
        let again = await ask.ask()
        try expect(again == .unread && phone.sends == 1, "read again, never sent again")
        // Then the phone's answer comes through: approved, with nothing sent twice.
        phone.reads = [.now(Phone.an(.done, phone: "Pixel"))]
        let last = await ask.ask()
        try expect(last == .approved && phone.sends == 1, "approved on the one ask")
    }),
    Test("what every screen draws for an ask comes from one place: not read stays not read, with Check again") {
        let end = Phone.an(.open, phone: "Pixel")
        let past = Date(timeIntervalSince1970: 1_797_969_600 + 3600)
        let unread = PhoneAsk.State(asked: end, shown: .notRead, lastReadFailed: true)
        try expect(unread.shown(at: past) == .notRead, "never worked out again as no answer")
        try expectEqual(HeldAsk.buttonKey(unread.shown(at: past)), "approval.check_again")
        let cancelled = PhoneAsk.State(asked: end, shown: .cancelled)
        try expect(cancelled.shown(at: past) == .cancelled && HeldAsk.buttonKey(.cancelled) == nil, "this Mac's Cancel: the first words again")
        let open = PhoneAsk.State(asked: end, shown: .waiting(left: "5:00"))
        try expect(open.shown(at: past) == .noAnswer, "read as open, past its end: no answer")
        try expectEqual(HeldAsk.buttonKey(open.shown(at: past)), "approval.ask_again")
        try expect(HeldAsk.buttonKey(nil) == nil, "no ask yet: the screen's own words")
    },
    Test("an ask read as still open past its end is no answer, and can be asked again", awaiting: { @MainActor in
        let phone = Phone()
        let ask = phone.ask(Phone.asked)
        _ = await ask.ask()
        phone.reads = [.now(Phone.an(.open, phone: "Pixel"))]
        let read = await ask.ask()
        try expect(read == .expired && !ask.unread, "KIFF still reads it open, past its end: no answer")
        try expect(ask.state?.shown == .noAnswer && HeldAsk.asksAgain(.noAnswer), "Ask again")
    }),
    Test("a refused ask adds a phone, goes to it, or can be asked again, as Windows' table") {
        let table: [(AskRefused, SignDoor.Next)] = [
            (.noPhoneToAsk, .addPhone), (.viewOnly, .addPhone), (.notAskable, .onPhone), (.askOpen, .askAgain),
            (.paused, .askAgain), (.staleCapped, .askAgain), (.unavailable, .askAgain), (.other, .askAgain),
        ]
        for (refused, next) in table { try expectEqual(SignDoor.after(refused), next) }
    },
    // One way to ask the phone: no screen sends, reads or waits on an ask of its own.
    Test("every screen asks the phone through the one ask") {
        guard let files = FileManager.default.enumerator(atPath: "Sources")?.compactMap({ $0 as? String }).filter({ $0.hasSuffix(".swift") })
        else { throw Failure(description: "no Sources") }
        var clients: [String] = [], askers: [String] = [], own: [String] = []
        for file in files {
            let text = try String(contentsOfFile: "Sources/" + file, encoding: .utf8)
            if text.contains("AsksClient(") { clients.append(file) }
            if text.contains("PhoneAsk(calls:") { askers.append(file) }
            if file.hasPrefix("App/"), text.contains("HeldAsk.grace") || text.contains(".check(asked") || text.contains("askReadEvery") {
                own.append(file)
            }
        }
        try expectEqual(clients, ["Core/approvals/PhoneAsk.swift"])
        // Needs you, Coach's cards, a version's switch and Card (VersionInstall), and a connection's new sign-in (Connect apps):
        // each through the one ask, none with its own client.
        try expectEqual(Set(askers), Set(["App/approvals/NeedsYou.swift", "App/coach/CoachView.swift", "App/taf/VersionInstall.swift",
                                          "App/connections/ConnectAppsView.swift"]))
        try expectEqual(own, [])
        let phoneAsk = try String(contentsOfFile: "Sources/Core/approvals/PhoneAsk.swift", encoding: .utf8)
        try expectEqual(phoneAsk.components(separatedBy: "AsksClient(").count, 2)
    },
]
