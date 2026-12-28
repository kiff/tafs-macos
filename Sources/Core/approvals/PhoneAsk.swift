import Foundation

/// One act asked of the phone, from the tap to its end, for every screen whose Approve asks it (`Asks`): Coach's start, its
/// tools step, a connection's approve, the taf's own Card, and a held call's Approve once. It's sent once, read again every
/// few seconds until KIFF's status ends it or it's past its end, and cancelled from here only on KIFF's word. A screen
/// draws `state` (`PhoneAskArea`) at each `changed`; `still` says whether the screen still stands for the session that
/// asked. As tafs-windows' `PhoneAsk`.
///
/// One at a time: a second tap while one is sent or waits sends nothing. An ask the phone didn't sign is never approved;
/// with no word from KIFF, the wait ends after the ask's end and `HeldAsk.grace`, never later than `longest` from the tap.
/// An ask whose screen went while it was being sent is cancelled at once, never left to expire on the phone; a sign-out
/// (KIFF's `401`) leaves nothing.
@MainActor
final class PhoneAsk {
    /// The ask sent, read again and cancelled, as the session (`AsksClient`): `Calls.session` makes them.
    struct Calls {
        let send: () async throws -> AskSent
        let check: (Asked) async throws -> AskChecked
        let cancel: (Asked) async throws -> AskChecked
    }

    /// How one ask came out, for the screen that sent it. `state` says which frame it shows.
    enum Outcome: Equatable {
        /// The phone signed it (KIFF's `done`): what the screen shows is read again.
        case approved
        /// The phone closed it unsigned: declined, or closed as changed while it waited (`stale`).
        case declined
        /// No answer: KIFF's `expired`, an ask KIFF ended (`ended`, the phone gone), or no word before its end.
        case expired
        /// KIFF didn't take it (`SignDoor.after` says what follows), with the phone it named; an answer that wasn't
        /// KIFF's, or a send that failed, is `.other`.
        case refused(AskRefused, phoneName: String?)
        /// This Mac's Cancel, as KIFF said it.
        case cancelled
        /// Nothing more to do here: the screen went, the session ended, nothing was sent, or one already waits.
        case stopped
        /// Past its end with its last read unanswered: how it ended isn't known (`HeldAsk.Shown.notRead`).
        case unread
    }

    /// What a screen draws for the ask: KIFF's view of it once taken, the frame it shows, the phone a refusal named, and
    /// why KIFF refused it.
    struct State: Equatable {
        var asked: Asked?
        var shown: HeldAsk.Shown
        /// The phone KIFF named in a refusal (a paused one), when no ask was taken.
        var phoneName: String? = nil
        /// Why KIFF didn't take it: `SignDoor.after` says whether a phone must be added first.
        var refused: AskRefused? = nil
        /// The last read of the ask got no answer from KIFF: past its end it's `notRead`, never no answer.
        var lastReadFailed = false

        /// What every screen draws for it at `date`, the one place that says it: cancelled and not read stay as they are
        /// (neither is KIFF's to say again), a taken ask is read by KIFF's end, a refused one as it was.
        func shown(at date: Date) -> HeldAsk.Shown {
            guard let asked, shown != .cancelled, shown != .notRead else { return shown }
            return HeldAsk.shown(asked, now: date)
        }
    }

    /// How often an open ask is read again: the phone's answer shows within this (seconds).
    static let readEvery: TimeInterval = 3
    /// The longest an ask is waited on from the tap, whatever end KIFF gave, before its grace (seconds): KIFF's asks last 5
    /// minutes.
    static let longest: TimeInterval = 5 * 60

    /// Where the ask is: nil before the first, and after a sign-out.
    private(set) var state: State?
    /// While the ask is being sent.
    private(set) var sending = false

    private let calls: Calls
    private let still: @MainActor () -> Bool
    private let changed: @MainActor () -> Void
    private let now: () -> Date
    private let pause: (TimeInterval) async throws -> Void
    /// Moves on with each ask and each `reset`: what comes back for an earlier one is dropped.
    private var round = 0
    /// The round whose wait is running.
    private var waiting: Int?
    /// How the ask with this id ended, from a read or from Cancel.
    private var ended: (id: String, outcome: Outcome)?

    init(calls: Calls, still: @escaping @MainActor () -> Bool, changed: @escaping @MainActor () -> Void = {}, now: @escaping () -> Date = Date.init,
         wait: ((TimeInterval) async throws -> Void)? = nil, state: State? = nil) {
        self.calls = calls
        // What the screen showed before this ask (an earlier one's end): kept when nothing is sent.
        self.state = state
        self.still = still
        self.changed = changed
        self.now = now
        self.pause = wait ?? { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }
    }

    /// Whether an ask is being sent, or waits on the phone: a tap now sends nothing.
    var waits: Bool { sending || waiting == round && state?.asked.map { !$0.status.isOver } == true }

    /// Whether the last ask is past its end with its last read unanswered: the next tap reads it again, and sends nothing.
    var unread: Bool { state?.shown == .notRead && state?.asked != nil }

    /// Asks the phone, and waits for its answer. One at a time: a second tap sends nothing, and one after an `unread` ask
    /// reads that ask again, never sending a second (the phone may have approved it).
    func ask() async -> Outcome {
        guard !waits else { return .stopped }
        if unread, let asked = state?.asked { return await readAgain(asked) }
        round += 1
        let mine = round
        let before = state
        sending = true
        changed()
        let sent: AskSent
        do { sent = try await calls.send() } catch { sent = .unexpected }
        if mine == round { sending = false }
        guard mine == round, still() else {
            // Gone while it was being sent: one that reached the phone is cancelled at once, never left to expire there.
            if case .asked(let late) = sent { _ = try? await calls.cancel(late) }
            return .stopped
        }
        switch sent {
        case .asked(let asked):
            show(State(asked: asked, shown: HeldAsk.shown(asked, now: now())))
            return await wait(asked.id, round: mine)
        case .refused(let why, let phone):
            show(State(asked: nil, shown: HeldAsk.shown(why, phoneName: phone), phoneName: phone, refused: why))
            return .refused(why, phoneName: phone)
        case .notAsked:
            // Nothing sent (nothing this session may ask for now): the screen is as it was.
            show(before)
            return .stopped
        case .signedOut:
            show(nil)
            return .stopped
        case .unexpected:
            show(State(asked: nil, shown: .notTaken))
            return .refused(.other, phoneName: nil)
        }
    }

    /// This Mac's Cancel: only KIFF's word ends the ask. Refused (it ended on the phone first) or not answered, it's read
    /// once, so the screen shows how it ended rather than counting down as if Cancel did nothing.
    func cancel() async {
        guard still(), let asked = state?.asked, !asked.status.isOver else { return }
        let answer = (try? await calls.cancel(asked)) ?? .unexpected
        if case .unexpected = answer {
            take(asked.id, (try? await calls.check(asked)) ?? .unexpected)
        } else {
            take(asked.id, answer)
        }
    }

    /// The session ended, or the screen let the ask go: nothing of it is kept, and what comes back for it is dropped.
    func reset() {
        round += 1
        sending = false
        waiting = nil
        ended = nil
        state = nil
        changed()
    }

    private func wait(_ id: String, round mine: Int) async -> Outcome {
        waiting = mine
        defer { if waiting == mine { waiting = nil } }
        // Never longer than an ask lasts, whatever end KIFF gave.
        let last = now().addingTimeInterval(Self.longest + HeldAsk.grace)
        while current(id, mine), let asked = state?.asked, !pastEnd(asked), now() < last {
            do { try await pause(Self.readEvery) } catch { return .stopped }
            guard current(id, mine), let open = state?.asked else { break }
            let read = (try? await calls.check(open)) ?? .unexpected
            guard mine == round else { return .stopped }
            take(id, read)
        }
        if let e = ended, e.id == id { return e.outcome }
        guard current(id, mine), let asked = state?.asked else { return .stopped }
        // Past its end with its last read unanswered: not known, never said as no answer; Check again reads it again.
        if state?.lastReadFailed == true {
            show(State(asked: asked, shown: .notRead, lastReadFailed: true))
            return .unread
        }
        // Past its end, read as still open: no answer, never approved.
        let over = Asked(id: asked.id, status: .expired, expiresAt: asked.expiresAt, phoneName: asked.phoneName)
        show(State(asked: over, shown: .noAnswer))
        return .expired
    }

    /// One more read of an ask whose end couldn't be read: how it ended, no answer if KIFF still reads it open, or still
    /// not read. Nothing is sent.
    private func readAgain(_ asked: Asked) async -> Outcome {
        round += 1
        let mine = round
        sending = true
        changed()
        let read = (try? await calls.check(asked)) ?? .unexpected
        if mine == round { sending = false }
        guard mine == round, still() else { return .stopped }
        take(asked.id, read)
        if let e = ended, e.id == asked.id { return e.outcome }
        guard let now = state else { return .stopped }
        if now.lastReadFailed {
            show(State(asked: asked, shown: .notRead, lastReadFailed: true))
            return .unread
        }
        return now.shown == .noAnswer ? .expired : .stopped
    }

    /// What a read or a cancel said, shown, and its end kept.
    private func take(_ id: String, _ read: AskChecked) {
        guard still(), let open = state?.asked, open.id == id, !open.status.isOver else { return }
        switch read {
        case .signedOut:
            ended = (id, .stopped)
            show(nil)
        case .unexpected:
            // Not answered: drawn again, for the time left, and past it as an ask whose end isn't known.
            state?.lastReadFailed = true
            changed()
        case .now(let fresh):
            guard fresh.id == id else { changed(); return }
            // KIFF names the phone when it's asked; a later read may not.
            let asked = Asked(id: fresh.id, status: fresh.status, expiresAt: fresh.expiresAt, phoneName: fresh.phoneName ?? open.phoneName)
            if let outcome = Self.outcome(asked.status) { ended = (id, outcome) }
            show(State(asked: asked, shown: HeldAsk.shown(asked, now: now())))
        }
    }

    /// How a status KIFF says is over ends the ask; nil while it waits.
    static func outcome(_ status: AskStatus) -> Outcome? {
        switch status {
        case .done: return .approved
        case .declined, .stale: return .declined
        case .expired, .ended: return .expired
        case .cancelled: return .cancelled
        case .open, .notKnown: return nil
        }
    }

    /// Whether ask `id` is still this screen's, of this round, and open.
    private func current(_ id: String, _ mine: Int) -> Bool {
        guard mine == round, still(), let asked = state?.asked else { return false }
        return asked.id == id && !asked.status.isOver
    }

    /// Past the ask's end and its grace, or an end that doesn't read.
    private func pastEnd(_ asked: Asked) -> Bool {
        guard let end = HeldAsk.end(asked) else { return true }
        return now() >= end.addingTimeInterval(HeldAsk.grace)
    }

    private func show(_ next: State?) {
        state = next
        changed()
    }
}

extension PhoneAsk.Calls {
    /// The session's own calls for an ask: KIFF's `asks` routes, each signed by this Mac's device key with nothing asked of
    /// the person (`AsksClient`). `ask` is the act's ask, made when it's sent (a screen reads what it asks for again
    /// first); nil sends nothing. Nil for a session that signs nothing.
    static func session(_ account: AccountClient, ask: @escaping @MainActor () async -> Ask?) -> PhoneAsk.Calls? {
        guard let sign = account.sign else { return nil }
        let client = AsksClient(transport: account.transport, session: account.session)
        return PhoneAsk.Calls(
            send: {
                guard let made = await ask() else { return .notAsked }
                return try await client.send(made, hasDeviceKey: true) { body in
                    try sign(HTTPRequest(method: "POST", path: Asks.path, body: body))
                }
            },
            check: { asked in try await client.check(asked) },
            cancel: { asked in
                guard let path = asked.path else { return .unexpected }
                return try await client.cancel(asked) { body in try sign(HTTPRequest(method: "POST", path: "\(path)/cancel", body: body)) }
            })
    }
}

/// What a screen's Approve does next, once KIFF refused to ask a phone.
enum SignDoor {
    enum Next: Equatable {
        /// The refusal passes: the phone can be asked again.
        case askAgain
        /// No phone can be asked: Approve offers to add this Mac with one, and nothing moves until it's done.
        case addPhone
        /// KIFF doesn't take this act as an ask: it's done on the phone.
        case onPhone
    }

    /// What follows a refused ask, the same on every screen that asks the phone, as tafs-windows' `SignDoor.After`: no phone
    /// to ask, or a computer KIFF now reads as view only, adds a phone; an act it doesn't take is done on the phone. Any
    /// other refusal passes.
    static func after(_ refused: AskRefused) -> Next {
        switch refused {
        case .noPhoneToAsk, .viewOnly: return .addPhone
        case .notAskable: return .onPhone
        case .askOpen, .paused, .unavailable, .staleCapped, .other: return .askAgain
        }
    }
}
