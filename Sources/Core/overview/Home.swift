import Foundation

/// The app's list (`GET /v1/home`): each taf with where its work stands, as tafs cloud counts
/// and words it. The app counts nothing itself and draws the lines as sent.
enum Home {
    /// Home's read: `can=reconnect` says this app draws Needs you's reconnects, so tafs cloud lists and counts them.
    static let path = "/v1/home?can=reconnect,ran_out"
    struct Taf: Decodable, Identifiable, Equatable {
        /// Its health, as tafs cloud reads it, ported from the iPad's `TafsCloud.Health`: its
        /// level, each reason as a line in the person's language, and the fixes tafs cloud decides
        /// for the lines that have one. The app decides nothing: an unknown level is drawn as its
        /// lines, and a fix of a kind it doesn't know is no button.
        struct Health: Decodable, Equatable {
            /// A way to fix what one line says: Coach with `say` in its box (`coach`), or Plan &
            /// usage (`credits`). `line` is the line's index.
            struct Fix: Decodable, Equatable {
                let line: Int
                let kind: String
                let words: String
                let say: String?

                enum CodingKeys: String, CodingKey { case line, kind, words, say }
                init(from decoder: Decoder) throws {
                    let c = try decoder.container(keyedBy: CodingKeys.self)
                    line = (try? c.decode(Int.self, forKey: .line)) ?? -1
                    kind = (try? c.decode(String.self, forKey: .kind)) ?? ""
                    words = (try? c.decode(String.self, forKey: .words)) ?? ""
                    say = (try? c.decodeIfPresent(String.self, forKey: .say)) ?? nil
                }
            }

            let level: String
            let lines: [String]
            let fixes: [Fix]

            enum CodingKeys: String, CodingKey { case level, lines, fixes }
            init(level: String, lines: [String], fixes: [Fix] = []) { self.level = level; self.lines = lines; self.fixes = fixes }
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                level = ((try? c.decodeIfPresent(String.self, forKey: .level)) ?? nil) ?? "healthy"
                // Each line on its own, as the iPad's `LenientItem<String>`: one that isn't words is
                // left out, never the others.
                struct Line: Decodable { let line: String?; init(from decoder: Decoder) throws { line = try? String(from: decoder) } }
                lines = (((try? c.decodeIfPresent([Line].self, forKey: .lines)) ?? nil) ?? []).compactMap(\.line)
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                struct Lenient: Decodable { let fix: Fix?; init(from decoder: Decoder) throws { fix = try? Fix(from: decoder) } }
                fixes = (((try? c.decodeIfPresent([Lenient].self, forKey: .fixes)) ?? nil) ?? []).compactMap(\.fix)
            }
            var healthy: Bool { level == "healthy" }
            /// Not healthy, with tafs cloud's lines for why, as the iPad's `needsAttention`.
            var needsAttention: Bool { !healthy && !lines.isEmpty }
            var failing: Bool { level == "failing" }

            /// The fixes for one line, of the kinds the app can act on, in tafs cloud's order.
            func fixes(for line: Int) -> [Fix] {
                fixes.filter { $0.line == line && ["coach", "credits"].contains($0.kind) && !$0.words.isEmpty && ($0.kind != "coach" || !($0.say ?? "").isEmpty) }
            }
        }

        /// The KIFF agent it acts as: what tells one row from another.
        let kiffAgent: String
        /// Its id at tafs cloud; nil for an agent tafs doesn't run.
        let tafID: String?
        /// Its Cards, the live ones first.
        let cards: [TafCard]
        let name: String
        /// Its colour, by its index in the palette.
        let color: Int
        /// working, paused, waiting, idle or stopped, as tafs cloud names it.
        let state: String
        /// tafs cloud's record of it: `active` or `paused`, as the iPad's `CloudTaf.status`
        /// (`status ?? "active"`). Pausing is read from this, never from `state`, which says
        /// `waiting` for a paused taf with a call held.
        let status: String
        /// Paused on tafs cloud, as the iPad's `CloudTaf.paused`.
        var paused: Bool { status == "paused" }
        /// The mascot's still on the taf's row in the tafs list, by tafs cloud's `state`: `working` while it runs,
        /// `needs-you` while it waits, else `idle`, as the iPhone's, Android's and Windows' rows and Talk's face. It names
        /// the picture (`mascot-<face>.png`); nothing in the list moves.
        var rowFace: String {
            switch state {
            case "working": return "working"
            case "waiting": return "needs-you"
            default: return "idle"
            }
        }
        /// Its calls held for the person.
        let waiting: Int
        /// What it does, in words.
        let jobSummary: String?
        /// Where its work stands, in tafs cloud's line.
        let workLine: String?
        /// Something went wrong last: the line is drawn as a warning.
        let attention: Bool
        /// Its next run, in tafs cloud's words ("Next run Mon 08:00"), and as a time.
        let nextRunWords: String?
        let nextRun: Date?
        /// When it last ran, as the list says (`last_run`): the Overview's Last result before its
        /// runs are read, and its place in the list, as the iPad's `CloudTaf.lastRun`.
        let lastRun: Date?
        /// What came of its job the last time it ran, as Home carries it (`last_result`): nil from a tafs cloud that doesn't send
        /// it, which leaves the Overview reading its runs; `.notRun` where tafs cloud says it hasn't run (`null`).
        let homeResult: HomeLastResult?
        /// When it last changed (a version, its Card, a setting), as tafs cloud says (`last_change`).
        let lastChange: Date?
        /// Whether it belongs in the sidebar now, as tafs cloud decides for every app (`relevant_now`); nil from a
        /// tafs cloud that doesn't say, when `relevant(held:now:)` decides by the iPad's own rule.
        let relevantNow: Bool?
        /// Whether this person may send in its chat, tafs cloud's one answer (`may_ask`, KIFF's `use`, which a message there is
        /// held to): Coach's `ask_taf` card hands into it only then. Only a JSON true says so; none, from a tafs cloud before it,
        /// hands into none.
        let mayAsk: Bool
        let health: Health?
        /// A taf with no schedule: it works from its chat.
        let unscheduled: Bool
        /// tafs cloud's status for its work: `working`, `idle`, `paused`.
        let workStatus: String?
        /// Its setup stopped partway: tafs cloud's words for it, in place of what it's doing.
        let finishWords: String?
        /// Where its results go that tafs cloud delivers (`door_reply`, `app`, `owner_email`),
        /// as sent; nil when tafs cloud doesn't say (Setup's Results go to then reads the dial).
        let results: [JSONValue]?
        /// Its doors, for Needs you's knocks; absent when it has none.
        let doors: [TafDoors.Light]?
        /// Its labels by id (kiff/tafs `docs/labels.md`), only on a taf that has any.
        let labels: [String]
        /// tafs cloud's words for the time zone its times are in, and, in amber, for a schedule kept
        /// in a zone other than the account's: drawn above its Card as sent, as the iPad's
        /// `CloudTaf.timeZoneWords` and `scheduleTimeZoneWords`. Nil when it sends none.
        let timeZoneWords: String?
        let scheduleTimeZoneWords: String?

        var id: String { kiffAgent }

        /// Its job in words, as the iPad's `KIFFMapping.taf`: tafs cloud's `job_summary`, else, for an
        /// agent tafs doesn't run, the Cards it works under ("Works under 2 KIFF Cards.").
        func job(_ words: Words) -> String {
            jobSummary ?? words.count("taf.works_under_cards", cards.filter(\.active).count)
        }

        /// Whether it is listed in the sidebar now, as the iPad's `relevantNow` (the owner's layout): tafs cloud's
        /// `relevant_now` whenever Home sends it; else it waits on the person (a held call, or tafs cloud's waiting), or
        /// it ran or changed in the last 24 hours. The rest are on the Overview, behind the mascot.
        func relevant(held: Bool, now: Date) -> Bool {
            if let relevantNow { return relevantNow }
            if held || waiting > 0 || state == "waiting" { return true }
            return [lastRun, lastChange].contains { $0.map { now.timeIntervalSince($0) < 24 * 60 * 60 } ?? false }
        }

        enum CodingKeys: String, CodingKey {
            case lastRun = "last_run", lastChange = "last_change", relevantNow = "relevant_now", homeResult = "last_result", mayAsk = "may_ask"
            case kiffAgent = "kiff_agent", tafID = "id", card, name, color, state, status, waiting, jobSummary = "job_summary"
            case work, nextRunWords = "next_run_words", nextRun = "next_run", health, unscheduled, finish, results, doors, labels
            case timeZoneWords = "time_zone_words", scheduleTimeZoneWords = "schedule_time_zone_words"
        }
        enum WorkKeys: String, CodingKey { case line, attention, status }
        enum FinishKeys: String, CodingKey { case taf, session, words }
        enum CardKeys: String, CodingKey { case cards }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kiffAgent = try c.decode(String.self, forKey: .kiffAgent)
            tafID = (try? c.decodeIfPresent(String.self, forKey: .tafID)) ?? nil
            // A Card that doesn't read is left out, never the taf.
            struct Lenient: Decodable { let card: TafCard?; init(from decoder: Decoder) throws { card = try? TafCard(from: decoder) } }
            let summary = try? c.nestedContainer(keyedBy: CardKeys.self, forKey: .card)
            cards = (summary.flatMap { (try? $0.decodeIfPresent([Lenient].self, forKey: .cards)) ?? nil } ?? []).compactMap(\.card)
            name = try c.decode(String.self, forKey: .name)
            state = try c.decode(String.self, forKey: .state)
            status = try c.decodeIfPresent(String.self, forKey: .status) ?? "active"
            color = ((try? c.decodeIfPresent(Int.self, forKey: .color)) ?? nil) ?? 0
            waiting = ((try? c.decodeIfPresent(Int.self, forKey: .waiting)) ?? nil) ?? 0
            func text(_ value: String?) -> String? {
                guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return value
            }
            jobSummary = text((try? c.decodeIfPresent(String.self, forKey: .jobSummary)) ?? nil)
            nextRunWords = text((try? c.decodeIfPresent(String.self, forKey: .nextRunWords)) ?? nil)
            let work = try? c.nestedContainer(keyedBy: WorkKeys.self, forKey: .work)
            workLine = text(work.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .line)) ?? nil })
            attention = work.flatMap { (try? $0.decodeIfPresent(Bool.self, forKey: .attention)) ?? nil } ?? false
            health = (try? c.decodeIfPresent(Health.self, forKey: .health)) ?? nil
            nextRun = (try? c.decodeIfPresent(Date.self, forKey: .nextRun)) ?? nil
            lastRun = (try? c.decodeIfPresent(Date.self, forKey: .lastRun)) ?? nil
            homeResult = HomeLastResult.read(c, .homeResult)
            lastChange = (try? c.decodeIfPresent(Date.self, forKey: .lastChange)) ?? nil
            relevantNow = (try? c.decodeIfPresent(Bool.self, forKey: .relevantNow)) ?? nil
            mayAsk = ((try? c.decodeIfPresent(Bool.self, forKey: .mayAsk)) ?? nil) ?? false
            unscheduled = ((try? c.decodeIfPresent(Bool.self, forKey: .unscheduled)) ?? nil) ?? false
            workStatus = text(work.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .status)) ?? nil })
            // One the app can show: its chat and its words, as the iPad's `Finish.usable`.
            let finish = try? c.nestedContainer(keyedBy: FinishKeys.self, forKey: .finish)
            func part(_ key: FinishKeys) -> String? { text(finish.flatMap { (try? $0.decodeIfPresent(String.self, forKey: key)) ?? nil })?.trimmingCharacters(in: .whitespacesAndNewlines) }
            finishWords = part(.taf) != nil && part(.session) != nil ? part(.words) : nil
            results = (try? c.decodeIfPresent([JSONValue].self, forKey: .results)) ?? nil
            // As the iPad's `HomeTaf.doors`: a list, or none; each door reads what it can.
            doors = try c.decodeIfPresent([TafDoors.Light].self, forKey: .doors)
            labels = HomeLabels.ids(c, .labels)
            timeZoneWords = text((try? c.decodeIfPresent(String.self, forKey: .timeZoneWords)) ?? nil)
            scheduleTimeZoneWords = text((try? c.decodeIfPresent(String.self, forKey: .scheduleTimeZoneWords)) ?? nil)
        }

        /// What "now" says, by its state, as the iPad's `KIFFMapping.taf`: waiting for the
        /// person, paused, halted, working from its chat, its next run (tafs cloud's words, else
        /// the time), running, acting under KIFF, or its Card not active. A setup stopped
        /// partway says tafs cloud's words for that instead.
        func now(_ words: Words, time: (Date) -> String) -> String {
            if let finishWords { return finishWords }
            // tafs cloud flags it (`work.attention`): its line, never a state or a next run (`TafState.attentionLine`).
            if let line = TafState.attentionLine(state: state, attention: attention, workLine: workLine) { return line }
            switch state {
            case "waiting": return words("taf.now.waiting_on_you")
            case "paused": return words("taf.state.paused")
            case "halted": return words("taf.now.halted")
            // tafs cloud's line when it sends one ("Works from its doors and its chat", tafs#2515), the app's own only when not.
            // Drawn through `visible`, as the phones do: no direction character in it can reorder what's around it.
            case "working" where unscheduled: return workLine.map(CallNames.visible) ?? words("taf.now.works_from_chat")
            case "working": return nextRunWords ?? nextRun.map { words("taf.now.next_run", ["time": time($0)]) } ?? words("taf.now.running")
            case "idle": return words("taf.now.acting_under_kiff")
            default: return words("taf.now.card_not_active")
            }
        }

        /// What went wrong last, before its next run, in tafs cloud's work line: when it flags
        /// it (`attention`), or when an idle taf isn't healthy, as the iPad's `healthNow`. The
        /// sidebar's row shows it in place of "now".
        var healthNow: String? {
            if let line = TafState.attentionLine(state: state, attention: attention, workLine: workLine) { return line }
            guard let workLine, workStatus == "idle" && health?.needsAttention == true else { return nil }
            return CallNames.visible(workLine)
        }
        /// The first thing wrong with it, in tafs cloud's words.
        var trouble: String? { health.flatMap { $0.healthy ? nil : $0.lines.first.map(CallNames.visible) } }
    }

    struct Page: Decodable, Equatable {
        let tafs: [Taf]
        /// Home's first line, counted by tafs cloud ("2 tafs working.").
        let headline: String?
        /// What waits for the person, counted once by tafs cloud so every screen agrees.
        let needsYouCount: Int?
        let needsYouWords: String?
        /// The doors tafs cloud offers here (docs/doors.md); absent when none, and the app shows
        /// no knocks.
        let doorsOffered: [String]?
        /// The steps the tafs handed their owner (`your_steps`), each read strictly, as the iPad's `Home`.
        let yourSteps: [YourStep]
        /// The account's labels, in the order to show them; none with no labelled taf, and the list
        /// draws no chips, as before (kiff/tafs `docs/labels.md`).
        let labels: [HomeLabel]
        /// Home's word for the labels' first chip (`labels_words.all`).
        let labelsAll: String?
        /// Coach's chats waiting on the person (`coach_waiting`), oldest first, only those Needs you
        /// can draw; and "Set all aside" (`coach_waiting_clear`) when it can be drawn.
        let coachWaiting: [CoachWaiting]
        let coachWaitingClear: CoachWaitingClear?
        /// Coach's chats that waited more than a day (`coach_waiting_older`): one line, counted nowhere; nil where there are none.
        var coachWaitingOlder: CoachWaitingOlder? = nil
        /// The runs of the person's own that wait on their taf's question (`replies_waiting`), oldest first, one per run,
        /// only those Needs you can open (kiff/tafs `docs/chat.md` "A taf's question").
        let repliesWaiting: [ReplyWaiting]
        /// How many requests for a currency the Card has no limit for Home lists
        /// (`card_unit_exceptions`), for Needs you's own count.
        let cardUnits: Int
        /// The tafs being set up (`setting_up`), each with Discard for the person who started it.
        let settingUp: [SettingUp]
        /// The saved sign-ins that need the owner (`sign_ins`): soon, or stopped and holding a run.
        let signIns: [SignInNeed]
        /// Apps whose sign-in ended, for a taf this person manages (`reconnects`, read with `can=reconnect`).
        let reconnects: [Reconnect]
        /// Steps a taf handed its person in the hosted browser (`your_turns`), then sends it held for them (`held_sends`).
        let yourTurns: [YourTurn]
        /// Questions that ran out in the last seven days (`ran_out`), each drawn in its taf's chat for its week and counted nowhere.
        let ranOut: [RanOut]
        /// tafs cloud couldn't read them (`ran_out_unread`), which is never the same as none.
        let ranOutUnread: Bool
        /// Needs you's one order (`needs_you_order`, `NeedsYouOrder`); nil while Home leaves it out, and the page keeps its own.
        var needsYouOrder: [NeedsYouRef]? = nil
        /// How the mascot moves (`look.mascot_motion`), the same for every account. Nil when Home sends no look, so the app
        /// keeps the last value it read (`simple` before the first); a look of another shape reads as `simple`.
        let mascotMotion: MascotMotion?
        /// tafs cloud's mark of what changed for this person (`changed`), from before Home's own reads: only ever compared with
        /// the one `GET /v1/home/changed` answers (`HomeMark`). Nil where Home leaves it out, and Home is then read as before.
        var changed: String? = nil

        enum CodingKeys: String, CodingKey {
            case settingUp = "setting_up", signIns = "sign_ins", reconnects
            case yourTurns = "your_turns", heldSends = "held_sends"
            case tafs, headline, needsYou = "needs_you", doorsOffered = "doors_offered", yourSteps = "your_steps", labels
            case labelsWords = "labels_words"
            case coachWaiting = "coach_waiting", coachWaitingClear = "coach_waiting_clear", coachWaitingOlder = "coach_waiting_older", cardUnits = "card_unit_exceptions"
            case repliesWaiting = "replies_waiting"
            case ranOut = "ran_out", ranOutUnread = "ran_out_unread", needsYouOrder = "needs_you_order"
            case look, changed
        }
        enum WordsKeys: String, CodingKey { case words, count }
        enum LookKeys: String, CodingKey { case mascotMotion = "mascot_motion" }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            // The tafs are the page: one that doesn't read makes it unreadable.
            tafs = try c.decode([Taf].self, forKey: .tafs)
            changed = ((try? c.decodeIfPresent(String.self, forKey: .changed)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
            let head = try? c.nestedContainer(keyedBy: WordsKeys.self, forKey: .headline)
            let line = head.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .words)) ?? nil }
            headline = line.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
            let needs = try? c.nestedContainer(keyedBy: WordsKeys.self, forKey: .needsYou)
            needsYouCount = needs.flatMap { (try? $0.decodeIfPresent(Int.self, forKey: .count)) ?? nil }
            needsYouWords = needs.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .words)) ?? nil }
            doorsOffered = try c.decodeIfPresent([String].self, forKey: .doorsOffered)
            yourSteps = try c.decodeIfPresent([YourStep].self, forKey: .yourSteps) ?? []
            labels = HomeLabels.list(c, .labels)
            labelsAll = HomeLabels.all(c, .labelsWords)
            coachWaiting = CoachWaiting.listed(c, .coachWaiting)
            coachWaitingClear = CoachWaitingClear.read(c, .coachWaitingClear)
            coachWaitingOlder = CoachWaitingOlder.read(c, .coachWaitingOlder)
            repliesWaiting = ReplyWaiting.listed(c, .repliesWaiting)
            struct Unit: Decodable { let unit: CardUnitException?; init(from decoder: Decoder) throws { unit = try? CardUnitException(from: decoder) } }
            cardUnits = (((try? c.decodeIfPresent([Unit].self, forKey: .cardUnits)) ?? nil) ?? []).compactMap(\.unit).count
            settingUp = SettingUp.listed(c, .settingUp)
            signIns = SignInNeed.listed(c, .signIns)
            // A step a taf handed its person, then a send the hosted browser held for them: one list, as on the iPhone.
            yourTurns = YourTurn.listed(c, .yourTurns) + YourTurn.listed(c, .heldSends).map { var t = $0; t.list = "held_sends"; return t }
            needsYouOrder = NeedsYouOrder.read(c, .needsYouOrder)
            ranOut = RanOut.list(c, .ranOut)
            ranOutUnread = ((try? c.decodeIfPresent(Bool.self, forKey: .ranOutUnread)) ?? nil) == true
            reconnects = Reconnect.listed(c, .reconnects)
            // Read leniently: a look of another shape is no look, never an unread Home.
            if c.contains(.look) {
                let look = try? c.nestedContainer(keyedBy: LookKeys.self, forKey: .look)
                mascotMotion = MascotMotion(served: look.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .mascotMotion)) ?? nil })
            } else {
                mascotMotion = nil
            }
        }
    }
}

/// Home's part of the recipes (`GET /v1/recipes`): tafs cloud's line for an account with no
/// taf yet ("Pick a job for your first taf."), read by the contract fixture `recipes-home.json`.
struct HomeWords: Decodable, Equatable {
    /// Whether Home shows it.
    let shown: Bool
    let words: String?

    enum Keys: String, CodingKey { case home }
    enum HomeKeys: String, CodingKey { case shown, words }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        let home = try? c.nestedContainer(keyedBy: HomeKeys.self, forKey: .home)
        shown = home.flatMap { (try? $0.decodeIfPresent(Bool.self, forKey: .shown)) ?? nil } ?? false
        let line = home.flatMap { (try? $0.decodeIfPresent(String.self, forKey: .words)) ?? nil }
        words = line.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    /// The line to draw: only when tafs cloud says Home shows it.
    var line: String? { shown ? words : nil }
}

extension CloudClient {
    /// tafs cloud's line for a Home with no taf.
    func homeWords() async throws -> HomeWords { try await get("/v1/recipes") }

    /// The app's list, as tafs cloud sends it.
    func home() async throws -> Home.Page { try await get(Home.path) }
}
