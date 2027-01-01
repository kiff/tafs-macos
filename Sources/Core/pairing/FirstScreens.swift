import Foundation

/// The first screens, as every app shows them (kiff/tafs contracts/flows/welcome.json, at the pin): "First you
/// understand. Then you're asked." Nobody is asked for a fingerprint before they know what a taf is, who Coach is, and
/// what they're saying yes to. tafs cloud keeps, once per person on any device, whether they've seen the first pages and
/// whether they've read the page about the fingerprint (`GET`/`POST /v1/me/welcome`); this Mac asks it, and decides by
/// no mark of its own. Each rule below is one of the shared file's, and its tests run every case of that file.
enum FirstScreens {
    static let path = "/v1/me/welcome"
    /// How long after a sign-in, at most, this Mac waits for tafs cloud's answer: with none by then the read is late,
    /// and the app opens with no first pages (`decided_within_ms`).
    static let decidedWithin: TimeInterval = 2

    /// What came of the read: tafs cloud's status and body as sent, never reached, or come after the wait ended.
    enum Answer: Equatable {
        case answered(status: Int, body: Data)
        case offline
        case late
    }

    /// What follows a sign-in: the first pages (`celebrate`, the shared file's name), the app with none, or nothing at
    /// all for a session that has ended or been replaced since the read was asked.
    enum Next: String, Equatable {
        case celebrate, app, nothing
    }

    /// The two marks tafs cloud keeps. A `show` that isn't a JSON true or false (a string, a number) is no answer.
    private struct Marks: Decodable {
        struct Mark: Decodable {
            let show: Bool?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                show = try? c.decodeIfPresent(Bool.self, forKey: .show)
            }
            enum CodingKeys: String, CodingKey { case show }
        }
        let welcome: Mark?
        let yes: Mark?
        let firstCard: Mark?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            welcome = try? c.decodeIfPresent(Mark.self, forKey: .welcome)
            yes = try? c.decodeIfPresent(Mark.self, forKey: .yes)
            firstCard = try? c.decodeIfPresent(Mark.self, forKey: .firstCard)
        }
        enum CodingKeys: String, CodingKey { case welcome, yes, firstCard = "first_card" }
    }

    /// The marks of a 200, or none: a refusal that carries a mark says nothing of the person.
    private static func marks(_ answer: Answer) -> Marks? {
        guard case .answered(let status, let body) = answer, status == 200 else { return nil }
        return try? JSONDecoder().decode(Marks.self, from: body)
    }

    /// The first pages show only for tafs cloud's 200 with `welcome.show` exactly true, in time, for the session still
    /// signed in. Any other answer opens the app with none: missing them once is better than showing them again.
    static func next(_ answer: Answer, sameSession: Bool) -> Next {
        guard sameSession else { return .nothing }
        return marks(answer)?.welcome?.show == true ? .celebrate : .app
    }

    /// The page about the fingerprint is the other way round: it shows unless tafs cloud says, whole, that they've read
    /// it, since a second reading costs nothing and a fingerprint asked with no word of what it does is what it ends.
    static func yesShows(_ answer: Answer) -> Bool {
        marks(answer)?.yes?.show != false
    }

    /// Where a page's button leads.
    enum To: Equatable {
        case page(String)
        /// Coach's own box, open on every device, one that can't sign too.
        case coach
        /// What they were about to approve, with that sheet's own button.
        case approve
        /// Where they were, with nothing approved.
        case back
    }

    /// Whether this person has approved a Card yet, as tafs cloud keeps it from KIFF's word of each yes, on whatever device
    /// (`first_card.show` in a 200): true for none yet, false for one, nil for no word (no answer, a refusal, an older tafs
    /// cloud, a show that isn't true or false).
    static func firstCardShows(_ answer: Answer) -> Bool? {
        marks(answer)?.firstCard?.show
    }

    /// The `tafs_approved` the shared rule takes: tafs cloud's word where it gave one, and only where it gave none, how many
    /// tafs this Mac's own list has approved.
    static func tafsApproved(said: Bool?, listed: Int) -> Int {
        switch said {
        case true?: return 0
        case false?: return max(listed, 1)
        case nil: return listed
        }
    }

    /// When a person's first taf's Card is shown to approve: its page shows only before their first approved taf, and
    /// "Looks right" leads to the page about the fingerprint, or straight to approving once that page is read. A taf with
    /// no Card to issue (the draft's `no_tools`, the flow's `no_card`) gets no page, which would show a Card with nothing
    /// in it: its approval goes on as before.
    static func firstCard(tafsApproved: Int, yesRead: Bool, noCard: Bool = false) -> To? {
        guard tafsApproved == 0, !noCard else { return nil }
        return yesRead ? .approve : .page("yes")
    }

    /// Leaving the first pages, by their last button or Skip: tafs cloud is told, and the pages close whatever it
    /// answers. When it didn't keep it, they show once more at the next sign-in, as tafs cloud says then.
    static func leave(_ cloud: CloudClient) async {
        _ = try? await cloud.post(path, body: [String: String]())
    }

    /// A tap on the page about the fingerprint. Its button tells tafs cloud it's read, and goes on to what they were
    /// approving, whatever tafs cloud answers; Not now, and the page opened by "Why?", send nothing and go on to nothing.
    enum Tap: Equatable {
        case go, leave, why
    }

    static func tapped(_ tap: Tap, _ cloud: CloudClient) async -> Bool {
        guard tap == .go else { return false }
        _ = try? await cloud.post(path, body: ["seen": "yes"])
        return true
    }

    /// The read, as a sign-in takes the session and before the account's own load, so a slow load never holds it: an
    /// answer later than `within` is late.
    static func read(_ cloud: CloudClient, within: TimeInterval = decidedWithin) async -> Answer {
        await withTaskGroup(of: Answer.self) { group in
            group.addTask {
                let request = HTTPRequest(method: "GET", path: path, headers: [
                    "Authorization": "Bearer \(cloud.session.accessToken)", "Accept": "application/json",
                    "Accept-Language": cloud.language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app(),
                ])
                guard let (status, body) = try? await cloud.transport.send(request) else { return .offline }
                return .answered(status: status, body: body)
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(within * 1_000_000_000))
                return .late
            }
            let first = await group.next() ?? .late
            group.cancelAll()
            return first
        }
    }

    /// The pages, in their order, by the keys of the shared words: no app writes a page's words or order.
    struct Page: Equatable {
        enum When: String { case signedIn = "signed_in", firstCard = "first_card", firstYes = "first_yes" }
        struct Action: Equatable {
            /// The key of its words; none where the sheet below draws its own (the fingerprint page's `go`).
            let words: String?
            let to: To
            /// Where it goes instead when the page about the fingerprint is read already.
            var read: To? = nil
        }
        /// The words for the device that will sign: a phone, a computer with a sensor or a code of its own, a passkey.
        struct DeviceWords: Equatable {
            let title: String
            let body: [String]
            let noteTitle: String
            let noteBody: String
        }
        let id: String
        let when: When
        let picture: String
        var title: String? = nil
        var body: [String] = []
        /// The example conversation on Coach's page: who says it, and the key of its words.
        var chat: [(from: String, words: String)] = []
        var back: String? = nil
        let leave: Action
        let go: Action
        var other: Action? = nil
        var on: [String: DeviceWords] = [:]

        static func == (a: Page, b: Page) -> Bool {
            a.id == b.id && a.when == b.when && a.picture == b.picture && a.title == b.title && a.body == b.body
                && a.chat.map(\.from) == b.chat.map(\.from) && a.chat.map(\.words) == b.chat.map(\.words)
                && a.back == b.back && a.leave == b.leave && a.go == b.go && a.other == b.other && a.on == b.on
        }
    }

    static let pages: [Page] = [
        Page(id: "taf", when: .signedIn, picture: "taf", title: "welcome.taf_title", body: ["welcome.taf_body", "welcome.taf_example"],
             leave: .init(words: "onboarding.skip", to: .coach), go: .init(words: "common.next", to: .page("coach_page"))),
        Page(id: "coach_page", when: .signedIn, picture: "chat", title: "welcome.coach_title",
             body: ["welcome.coach_body", "welcome.coach_split"],
             chat: [("person", "welcome.example_ask"), ("coach", "welcome.example_coach"), ("person", "welcome.example_answer")],
             back: "taf", leave: .init(words: "onboarding.skip", to: .coach), go: .init(words: "welcome.talk_to_coach", to: .coach)),
        Page(id: "card", when: .firstCard, picture: "own_card", title: "welcome.card_title",
             body: ["welcome.card_body", "welcome.card_approving"],
             leave: .init(words: "common.not_now", to: .back), go: .init(words: "welcome.looks_right", to: .page("yes"), read: .approve),
             other: .init(words: "welcome.change", to: .coach)),
        Page(id: "yes", when: .firstYes, picture: "fingerprint", back: "card",
             leave: .init(words: "common.not_now", to: .back), go: .init(words: nil, to: .approve),
             on: [
                "phone": .init(title: "welcome.yes_title", body: ["welcome.yes_body_phone"],
                               noteTitle: "welcome.stays_phone", noteBody: "welcome.seen_phone"),
                "computer": .init(title: "welcome.yes_title", body: ["welcome.yes_body_computer"],
                                  noteTitle: "welcome.stays_computer", noteBody: "welcome.seen_computer"),
                "key": .init(title: "welcome.yes_title_key", body: ["welcome.yes_body_key"],
                             noteTitle: "welcome.stays_key", noteBody: "welcome.seen_key"),
             ]),
    ]

    /// "Why?", beside every fingerprint, passkey or key asked for: it opens the page about the fingerprint over what
    /// they were doing, with a way back and no button that approves, and records nothing.
    static let why = "welcome.why"
}
