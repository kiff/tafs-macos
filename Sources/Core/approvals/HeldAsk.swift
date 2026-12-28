import Foundation

/// A held call's Approve once on a Mac that can't sign (KIFF's `phone`): this Mac asks the phone (`Ask.approveOnce`),
/// and the card says where the ask is, in the design's frames for approving from a computer: M2 while it waits, M3 once
/// it's over. The phone reads the hold itself and signs its own answer; this Mac only reads the ask's status.
enum HeldAsk {
    /// What the card shows for one ask.
    enum Shown: Equatable {
        /// M2: sent, with the time left, and Cancel.
        case waiting(left: String)
        /// M3: the phone approved it; the call leaves Needs you as any answered one does.
        case approved
        /// M3: the phone declined it. Nothing was sent; Ask again.
        case declined
        /// M3: no answer before the ask's end. Nothing was sent; Ask again.
        case noAnswer
        /// KIFF paused this computer's asks (three misses in an hour): only the phone lifts it, so no Ask again.
        case paused
        /// No phone to ask: KIFF ended the ask (a device removed) or has none for this computer (`no_phone_to_ask`).
        /// The in-force "can't approve here" line, with no Ask again.
        case noPhone
        /// KIFF named the person's own phone, which is there and signed out of tafs (`no_phone_to_ask` with `phone_name`): sign in
        /// there again, then Ask again. Never Add this Mac, since the phone it would add is the one that's signed out.
        case phoneSignedOut
        /// KIFF didn't take the ask for another reason (one already open, unavailable): its refusal, and Ask again.
        case notTaken
        /// This Mac's Cancel: the reply stays held, with no line, and Send asks again.
        case cancelled
        /// The phone closed it as changed while it waited (KIFF's `stale`): nothing was signed; Ask again shows the new one.
        case changed
        /// Past its end, and its last read got no answer from KIFF: how it ended isn't known here, and the phone may have
        /// approved it, so it's never said as no answer. Check again reads this same ask once more, never sends a second
        /// (tafs-windows' `HeldAskScreen.Unread`).
        case notRead
    }

    /// Whether this card offers Approve once by asking the phone: this session asks its phone, and KIFF says the call is
    /// askable (`HeldCall.askable`, KIFF's `heldAskable`): approvable once, still held, not Coach's install, and not one only
    /// the phone answers, a purchase or a sealed fill. The rule is KIFF's alone, as its card exceptions say: this Mac keeps
    /// no copy of it. A hold this Mac reads only in part is refused, never asked: it can't say what it would send.
    static func offers(_ call: HeldCall, mayAsk: Bool) -> Bool {
        mayAsk && call.askable && !call.partlyRead && Ask.approveOnce(heldID: call.id) != nil
    }


    /// Where an ask KIFF took is, at `now`. An ask still open, or in a word this app doesn't know, waits until its end,
    /// then reads as no answer: a wait never shows as done without the phone's `done`.
    static func shown(_ asked: Asked, now: Date) -> Shown {
        switch asked.status {
        case .done: return .approved
        case .declined: return .declined
        case .expired: return .noAnswer
        case .ended: return .noPhone
        case .cancelled: return .cancelled
        case .stale: return .changed
        case .open, .notKnown:
            // Read on for `grace` past the end, as Windows and Linux do, so a late answer from the phone still shows.
            guard let end = Self.end(asked), end.addingTimeInterval(grace) > now else { return .noAnswer }
            return .waiting(left: left(until: end, at: now))
        }
    }

    /// How long past its end an ask KIFF still reads as open is read again, before it's no answer (seconds).
    static let grace: TimeInterval = 30

    /// What a refused ask shows.
    static func shown(_ refused: AskRefused, phoneName: String? = nil) -> Shown {
        if refused == .noPhoneToAsk, phoneName != nil { return .phoneSignedOut }
        switch refused {
        case .paused: return .paused
        case .noPhoneToAsk, .viewOnly, .notAskable: return .noPhone
        default: return .notTaken
        }
    }

    /// Whether the card offers Ask again: after a decline, no answer, an ask not taken, or a pause (once it's lifted on the
    /// phone, the card needs a button; KIFF says paused again if it isn't); never while waiting, once approved, or with no
    /// phone to ask.
    static func asksAgain(_ shown: Shown) -> Bool {
        switch shown {
        case .declined, .noAnswer, .notTaken, .cancelled, .changed, .notRead, .paused, .phoneSignedOut: return true
        case .waiting, .approved, .noPhone: return false
        }
    }

    /// A second line under the first, where the outcome has a way out of its own: a paused computer says how the pause is
    /// lifted, on the phone (`approval.ask_paused_how`), so "for now" never stands alone.
    static func how(_ shown: Shown) -> String? {
        shown == .paused ? "approval.ask_paused_how" : nil
    }

    /// Whether Decline stands under the panel (the card on a computer, all three computers alike): once an ask ended
    /// with no yes and its end is known (a no on the phone, no answer, a change, an ask not taken, no phone or paused), so
    /// a person can be rid of the card. Never while the phone has it (Cancel alone), once approved, or where its end couldn't
    /// be read (Check again alone: the yes may have gone through). After this Mac's own Cancel the card's buttons are back.
    static func declines(_ shown: Shown) -> Bool {
        switch shown {
        case .declined, .noAnswer, .notTaken, .changed, .noPhone, .paused, .phoneSignedOut: return true
        case .waiting, .approved, .notRead, .cancelled: return false
        }
    }

    /// The asking button's words once an ask was made: Check again where its end couldn't be read (it reads, and sends
    /// nothing), Ask again otherwise; nil before any ask or after this Mac's own Cancel, where the screen's own first words
    /// stand.
    static func buttonKey(_ shown: Shown?) -> String? {
        switch shown {
        case nil, .cancelled?: return nil
        case .notRead?: return "approval.check_again"
        default: return "approval.ask_again"
        }
    }

    /// The line's key in the app's words, and its values (the words' table for each outcome): an ask not taken says it
    /// didn't go through (its `{what}` is the button's own words, filled where it's drawn), and this Mac's own Cancel shows
    /// nothing new (nil). While waiting,
    /// the in-force `approval.sent_to_device` stands above this line.
    static func line(_ shown: Shown, device: String) -> (key: String, values: [String: String])? {
        switch shown {
        case .waiting(let left): return ("approval.ask_wait_left", ["time": left])
        // With no phone KIFF named, each outcome's own unnamed line ("your phone"), never a blank or a stand-in name.
        case .approved: return named("approval.ask_approved_on", device)
        case .declined: return named("approval.ask_declined_on", device)
        case .noAnswer: return named("approval.ask_no_answer", device)
        case .paused: return named("approval.ask_paused", device)
        case .noPhone: return ("approval.device_can_not_approve_approve", [:])
        case .phoneSignedOut: return named("approval.phone_signed_out", device)
        case .notTaken: return ("common.didnt_go_through", ["why": ""])
        case .cancelled: return nil
        case .changed: return named("approval.ask_stale", device)
        case .notRead: return ("needs_you.request_not_read", ["why": ""])
        }
    }

    /// A line that names the phone, or its `_unnamed` twin when KIFF named none.
    private static func named(_ key: String, _ device: String) -> (key: String, values: [String: String]) {
        device.isEmpty ? (key + "_unnamed", [:]) : (key, ["device": device])
    }

    /// "4:12": minutes and seconds left, never below 0:00.
    static func left(until end: Date, at now: Date) -> String {
        clock(max(0, Int(end.timeIntervalSince(now).rounded(.down))))
    }

    /// A time left as a clock: m:ss, or h:mm:ss from an hour. The one formatter for every countdown on the Mac: an ask's
    /// wait here, and a held call's time left in Needs you (`NeedsYouView.left`).
    static func clock(_ seconds: Int) -> String {
        seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// The ask's end as a date, read as `Asked.isTime` takes one.
    static func end(_ asked: Asked) -> Date? {
        guard Asked.isTime(asked.expiresAt) else { return nil }
        var text = asked.expiresAt.uppercased().replacingOccurrences(of: " ", with: "T")
        // The fraction is read apart (ISO8601DateFormatter on macOS 12 takes at most three digits), then added back.
        var fraction = 0.0
        if let dot = text.firstIndex(of: "."), let zone = text[dot...].firstIndex(where: { $0 == "Z" || $0 == "+" || $0 == "-" }) {
            fraction = Double("0" + text[dot..<zone]) ?? 0
            text.removeSubrange(dot..<zone)
        }
        // A leap second reads as the second before it.
        let leap = text.count > 19 && text[text.index(text.startIndex, offsetBy: 17)...].hasPrefix("60")
        if leap { text.replaceSubrange(text.index(text.startIndex, offsetBy: 17)..<text.index(text.startIndex, offsetBy: 19), with: "59") }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text).map { $0.addingTimeInterval(fraction) }
    }
}
