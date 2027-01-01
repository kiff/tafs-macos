import Foundation

/// A taf's versions, like app builds (`GET /v1/tafs/{id}/versions`), ported from the iPad's
/// `TafsCloud.Version`, `TrialSummary`, `Switching` and `VersionsPanel`'s lines. Installing one is
/// `VersionSwitch`; trying one is `Trials`.
enum TafVersions {
    /// One trial of a version that ended: when, how many calls, and how it ended.
    struct Trial: Decodable, Equatable {
        let started: Date
        let ended: Date
        /// installed, back, idle or replaced.
        let why: String
        let calls: Int
        let held: Int
        let refused: Int
    }

    struct Version: Decodable, Equatable, Identifiable {
        let n: Int
        /// What changed, in plain words.
        let note: String?
        /// Who made it: the owner's subject, or "setup".
        let by: String?
        /// Who made it, in tafs cloud's words ("By Coach mode", "By you").
        let byWords: String?
        let created: Date
        let live: Bool
        /// The KIFF draft whose confirmation brings its Card, while it isn't confirmed.
        let draft: String?
        let trials: [Trial]
        /// Its person said no to it (Decline on its card, or to Coach): it takes no yes any more, on any app, and `declinedWords`
        /// says so in tafs cloud's words (contracts/taf-versions-declined.json). A field of another shape is no answer.
        var declined = false
        var declinedWords: String?
        var id: Int { n }

        enum CodingKeys: String, CodingKey { case n, note, by, created, live, draft, trials, declined, byWords = "by_words", declinedWords = "declined_words" }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            n = try c.decode(Int.self, forKey: .n)
            // Drawn as KIFF's lines are (`HeldCall.asDrawn`), the marks that hide or turn text taken out, and one that shows nothing is
            // no note, on the sheet, a try and the install ask alike, as the iPhone's `askNote`.
            note = try c.decodeIfPresent(String.self, forKey: .note).flatMap { HeldCall.showsNothing($0) ? nil : HeldCall.asDrawn($0) }
            by = try c.decodeIfPresent(String.self, forKey: .by)
            byWords = try c.decodeIfPresent(String.self, forKey: .byWords)
            created = try c.decode(Date.self, forKey: .created)
            live = try c.decode(Bool.self, forKey: .live)
            draft = try c.decodeIfPresent(String.self, forKey: .draft)
            trials = try c.decodeIfPresent([Trial].self, forKey: .trials) ?? []
            declined = ((try? c.decodeIfPresent(Bool.self, forKey: .declined)) ?? nil) == true
            declinedWords = ((try? c.decodeIfPresent(String.self, forKey: .declinedWords)) ?? nil)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }

        /// tafs cloud's word for it once its person said no, else nil; with no word sent, the shared "Declined".
        func declinedSaid(_ words: Words) -> String? { declined ? declinedWords ?? words("coach.answer.declined_short") : nil }
    }

    /// A switch to version n under way: nothing of the taf runs until it ends.
    struct Switching: Decodable, Equatable {
        let n: Int
        /// The KIFF draft whose confirmation it waits for.
        let draft: String?
        let at: Date
        /// What the version changes against the live one, as tafs cloud worked it out (the iPad's `VersionChange`). tafs
        /// cloud sends it beside `switching` in the switch's answer, never inside it (`TafVersions.begun`), so it's set
        /// from there, and a `switching` read anywhere else has none.
        var change: VersionChange? = nil

        enum CodingKeys: String, CodingKey { case n, draft, at }

        init(n: Int, draft: String?, at: Date, change: VersionChange? = nil) {
            self.n = n; self.draft = draft; self.at = at; self.change = change
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            n = try c.decode(Int.self, forKey: .n)
            draft = try c.decodeIfPresent(String.self, forKey: .draft)
            at = try c.decode(Date.self, forKey: .at)
        }
    }

    /// What a version changes against the live one, as tafs cloud worked it out for the switch (kiff/tafs docs/api.md,
    /// the switch's `change`), as the iPad's `TafsCloud.VersionChange`: `words` (only its instructions), `narrow` (it
    /// widens nothing in force) or `widen`, what differs, and whether a plain tap installs it (`confirm`: `tap` or
    /// `fingerprint`). tafs cloud works it out again at `…/live` and refuses an unsigned install it wouldn't allow, so this
    /// decides only what the Mac asks first. Read leniently: anything missing or odd reads as `widen` and `fingerprint`,
    /// so an answer the Mac can't read never installs on a click.
    struct VersionChange: Decodable, Equatable {
        let kind: String
        let changed: [String]
        let confirm: String

        init(kind: String, changed: [String] = [], confirm: String) {
            self.kind = kind; self.changed = changed; self.confirm = confirm
        }

        enum CodingKeys: String, CodingKey { case kind, changed, confirm }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = (try? c.decode(String.self, forKey: .kind)) ?? "widen"
            changed = (try? c.decode([String].self, forKey: .changed)) ?? []
            confirm = (try? c.decode(String.self, forKey: .confirm)) ?? "fingerprint"
        }

        /// A plain click installs it: tafs cloud said `tap`, for a kind that widens nothing. A `tap` on `widen`, or on a
        /// kind the Mac doesn't know, asks the security key all the same.
        var installsOnTap: Bool { confirm == "tap" && (kind == "words" || kind == "narrow") }

        /// What the Install prompt says it changes, as the iPad's `tapLine`.
        func line(_ words: Words) -> String { words(kind == "narrow" ? "version.tap_narrow" : "version.tap_words") }
    }

    /// A switch just begun: tafs cloud's switch, and its words when it stopped runs that were in the way.
    struct Begun: Equatable {
        let switching: Switching
        let stoppedWords: String?
    }

    /// The switch's answer (`POST …/versions/{n}/switch`), as tafs cloud sends it and the iPad reads it:
    /// `{switching, change, stopped, words}`, with `change` beside `switching`. A `change` that doesn't read is as if
    /// absent, so the version asks the key.
    static func begun(_ body: Data) throws -> Begun {
        struct Run: Decodable {}
        struct Lenient: Decodable {
            let value: VersionChange?
            init(from decoder: Decoder) throws { value = try? VersionChange(from: decoder) }
        }
        struct Answer: Decodable { let switching: Switching; let change: Lenient?; let stopped: [Run]?; let words: String? }
        guard let answer = try? AccountClient.decoder.decode(Answer.self, from: body) else { throw KIFFError.unreadable }
        var switching = answer.switching
        switching.change = answer.change?.value
        return Begun(switching: switching, stoppedWords: answer.stopped?.isEmpty == false ? answer.words : nil)
    }

    struct State: Decodable, Equatable {
        let versions: [Version]
        let switching: Switching?
    }

    /// Under a version: who made it, when, and that it brings a new Card, as the iPad's `byline`.
    static func byline(_ v: Version, _ words: Words, when: (Date) -> String) -> String {
        // One its person declined brings nothing: it says so, in tafs cloud's word, in place of the Card it would have brought.
        [v.byWords, when(v.created), v.declinedSaid(words) ?? (v.draft == nil ? nil : words("version.brings_new_card"))]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// One ended trial, in a line: "Tried 21 Oct · 3 calls, 1 held · went back", as `tried`.
    static func tried(_ t: Trial, _ words: Words, day: (Date) -> String) -> String {
        let counts = [words.count("version.tried.calls", t.calls),
                      t.held > 0 ? words.count("version.tried.held", t.held) : nil,
                      t.refused > 0 ? words.count("version.tried.refused", t.refused) : nil].compactMap { $0 }.joined(separator: ", ")
        let how: String
        switch t.why {
        case "installed": how = words("version.tried.installed")
        case "back": how = words("version.tried.went_back")
        case "idle": how = words("version.tried.ended_unused")
        default: how = words("version.tried.ended")
        }
        return [words("version.tried.on", ["date": day(t.started)]), counts, how].joined(separator: " · ")
    }

    /// tafs cloud's word for version `n` once its person said no to it, or nil while it hasn't or isn't read.
    static func declined(_ versions: [Version]?, _ n: Int, _ words: Words) -> String? {
        versions?.first { $0.n == n }?.declinedSaid(words)
    }

    /// The header's way in: "Version 3 · live", else "Versions".
    static func headerLine(_ versions: [Version]?, _ words: Words) -> String {
        guard let live = versions?.first(where: \.live) else { return words("version.title") }
        return words("version.live_number", ["version": String(live.n)])
    }
}

extension CloudClient {
    /// A taf's versions, oldest first, the live one marked, and a switch under way.
    func versions(of taf: String) async throws -> TafVersions.State {
        try await get("/v1/tafs/\(Self.escaped(taf))/versions")
    }

    /// Begins switching to version n, as the iPad's `beginSwitch` (`TafsCloud.swift:2777`): nothing of the taf runs until
    /// the switch ends, and tafs cloud answers with the KIFF draft it waits for, if any. `redraft` drafts its Card again;
    /// `stopBlocking` stops what's in the way first. With tafs cloud's words when it stopped any run. Not signed: it gives
    /// nothing, and the Card's confirm is KIFF's.
    func beginSwitch(of taf: String, version n: Int, redraft: Bool = false, stopBlocking: Bool = false) async throws -> TafVersions.Begun {
        struct Body: Encodable {
            let redraft: Bool
            let stopBlocking: Bool
            enum CodingKeys: String, CodingKey { case redraft, stopBlocking = "stop_blocking" }
        }
        return try TafVersions.begun(try await post("/v1/tafs/\(Self.escaped(taf))/versions/\(n)/switch", body: Body(redraft: redraft, stopBlocking: stopBlocking)))
    }

    /// Makes version n live, as the iPad's `makeLive`: tafs cloud refuses (409) while its Card isn't confirmed in KIFF.
    /// `assertion`, for a version with no Card to confirm: the security key's over this exact request
    /// (`KeyAct.installVersion`, empty body), sent as `KIFF-Passkey-Assertion`, so tafs cloud asks KIFF whether this
    /// person signed it. A version whose Card KIFF confirmed goes without one, as the iPad's.
    func makeLive(of taf: String, version n: Int, assertion: String? = nil) async throws {
        struct Answer: Decodable { let live: Int }
        var headers = ["Authorization": "Bearer \(session.accessToken)", "Accept": "application/json",
                       "Accept-Language": language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app()]
        if let assertion { headers[Passkeys.headerName] = assertion }
        let (status, body) = try await transport.send(HTTPRequest(method: "POST", path: KeyAct.installVersion(taf: taf, n: n).path, headers: headers))
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: body) }
        let _: Answer = try decoded(body)
    }

    /// Drops a switch under way, as the iPad's `cancelSwitch`: the live version runs again. It
    /// gives no authority, so it isn't signed.
    @discardableResult
    func cancelSwitch(of taf: String) async throws -> Bool {
        struct Answer: Decodable { let cancelled: Bool }
        let request = HTTPRequest(method: "DELETE", path: "/v1/tafs/\(Self.escaped(taf))/switching", headers: [
            "Authorization": "Bearer \(session.accessToken)", "Accept": "application/json",
            "Accept-Language": language, "User-Agent": "tafs-macos", "X-Tafs-App": CloudClient.app(),
        ])
        let (status, body) = try await transport.send(request)
        guard (200..<300).contains(status) else { throw CloudRefusal(status: status, body: body) }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: body) else { throw KIFFError.unreadable }
        return answer.cancelled
    }
}
