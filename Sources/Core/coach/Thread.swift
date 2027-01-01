import Foundation

/// A chat with Coach or a taf, as tafs cloud orders it (`GET /v1/tafs/{id}/conversation`):
/// one list of messages, cards and held calls by time. The app draws the list as it comes,
/// and places or folds nothing itself.
enum Thread {
    struct Message: Equatable {
        /// tafs cloud's id for it, when it sends one.
        let id: String?
        let at: Date?
        /// `owner` (the person) or `taf`.
        let from: String
        /// `kickoff` (a job's instruction, shown as a small note), `continued` (where a chat that follows a quiet one starts:
        /// its earlier messages carried over, in tafs cloud's words, drawn as a quiet divider), or `message`.
        let kind: String
        let text: String
        /// What the run did before these words: how long it worked, and its steps.
        var work: Work?
        /// The chat it's in, as tafs cloud names it: a report of it names the chat too.
        var session: String? = nil
        /// The files sent with it, by name, as the iPad's `ChatMessage.attachments`.
        var attachments: [AttachmentRef] = []
        /// On a job run's report: where its result went, in tafs cloud's words ("Sent to Google Sheets · Refunds 2026"),
        /// as the iPad's `delivered`. Drawn as written, above the taf's words; none where tafs cloud sends none or a blank.
        var delivered: String? = nil
        /// On a run's last message: what the run did, counted from the record, in tafs cloud's words ("From the record:
        /// 5 done · 1 refused"), as the iPad's `counted`. Drawn as written, under the taf's words. This app counts nothing.
        var counted: String? = nil
        /// A connection its work asked for that the connection server refused, as the iPad's `refused`: tafs cloud's
        /// lines, drawn under the taf's words, never folded.
        var refused: Refused? = nil

        /// The senders tafs cloud names that this app draws: the person, the taf, and a call's voice
        /// (`contracts/voice-call-turns.json`). A message from any other (one tafs cloud adds later) is left out of the
        /// thread, never drawn on the taf's side as its answer, and never a failed read.
        static let senders: Set<String> = ["owner", "taf", "voice"]

        /// The person's typed words. Their words said in a call are `said`, never `owner`, so nothing that reads the
        /// person's last typed message (an answer to a card, a wait for the taf's answer) takes a spoken turn for one.
        var fromPerson: Bool { from == "owner" }
        /// A call's turn (`spoken: true`): the person's words (`said`) or the voice's (`voice`), drawn as said in a call.
        var spoken: Bool { from == "said" || from == "voice" }

        /// The sender as drawn: an `owner` message marked spoken is the person's words said in a call.
        static func sender(_ from: String, spoken: Bool) -> String { from == "owner" && spoken ? "said" : from }
        var isNote: Bool { kind == "kickoff" }
        /// The first item of a chat that follows a quiet one (tafs cloud's `continued`): its words as sent, as a divider.
        var isContinued: Bool { kind == "continued" }

        /// tafs cloud's lines around a taf's words, as the iPad's `runLines`: where the run's result went above, what
        /// the run did under. The person's message and a run's kickoff have none.
        var runLines: (above: String?, under: String?) {
            guard from == "taf", !isNote, !isContinued else { return (nil, nil) }
            return (delivered, counted)
        }

        /// The refused connection drawn under a taf's words, as the iPad's `refusedLines`: none on the person's message
        /// or a run's kickoff.
        var refusedLines: Refused? { from == "taf" && !isNote && !isContinued ? refused : nil }

        /// A refused connection's lines, each tafs cloud's words, as the iPad's `ChatMessage.Refused`: the step's
        /// ("Coach couldn't connect Shippo yet"), the server's reason, and what to do next.
        struct Refused: Equatable {
            let words: String
            let why: String?
            let next: String
            /// Its lines, in order, the blank ones left out.
            var lines: [String] { [words, why ?? "", next].compactMap(Message.line) }
        }

        /// One of tafs cloud's lines as the app draws it, as the iPad's `ChatMessage.line`: as written, without the
        /// space around it; none for a blank one.
        static func line(_ words: String?) -> String? {
            guard let trimmed = words?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
            return trimmed
        }
    }

    /// A run's work, on its first message: the time from its start to its last words, and the
    /// steps it took, in tafs cloud's words. A step with no words isn't shown; its tool's name
    /// never is.
    struct Work: Equatable {
        struct Step: Equatable {
            let words: String
            let failed: Bool
            /// tafs cloud's one line of why it failed.
            let why: String?
            /// Refused back unmade: nothing reached KIFF or the app, so it isn't a failure.
            let notMade: Bool
        }
        let ms: Int
        let steps: [Step]

        /// How long it worked, in the shared words by the iPad's rule: "32 s" under a minute,
        /// else "1 min 59 s".
        func took(_ words: Words) -> String {
            let seconds = max(1, Int((Double(ms) / 1000).rounded()))
            if seconds < 60 { return words("work.duration.seconds", ["seconds": String(seconds)]) }
            return words("work.duration.minutes", ["minutes": String(seconds / 60), "seconds": String(seconds % 60)])
        }
    }

    /// A card Coach or a taf showed. The run pauses on one that waits, and its answer goes
    /// back as data, never as text in the chat.
    struct Card: Equatable {
        struct Option: Equatable {
            let label: String
            let value: String
        }
        /// Unique in the thread: a card is known by it, never only by the name the model gave it.
        let key: String
        /// When it was shown, as tafs cloud keeps it.
        var at: Date?
        /// The name the model gave it: what an answer is sent to.
        let id: String
        /// `confirm`, `questions`, `approval`, `sign_in`, or a kind that only shows something.
        let type: String
        /// The chat it is in.
        let session: String?
        /// The run that showed it, as the thread serves it: what a line typed under a taf's question names (`ChatTarget.Answers`).
        var run: String?
        let title: String?
        let text: String?
        let options: [Option]
        /// `owner` when its run waits on the person; `service` when tafs cloud answers it.
        let waits: String?
        /// tafs cloud's answer to it: `answered`, `wrote` (the person wrote past it) or
        /// `no_answer` (it stopped waiting). Nil while none is recorded.
        let answerState: String?
        /// What was answered, in tafs cloud's words: only for an answer the person chose.
        let answered: String?
        /// Coach took the card back (tafs cloud's `taken_back`, served with `no_answer`), with tafs cloud's own words for it
        /// ("Taken back by Coach") where it sends them: it's drawn folded, never as still asking, and never as answered.
        var takenBack = false
        var takenBackWords: String? = nil
        /// A plan's steps (`steps`): each with its label and whether it is done.
        var plan: [PlanStep] = []
        /// `info`, `success`, `warning` or `error`, for a notice.
        var tone: String?
        /// tafs cloud's line for a plan ("Done · 2 of 2", "Step 2 of 3: …").
        var planLine: String?
        /// The taf a hand-over (`result`) is about: its name, and its KIFF agent.
        var tafName: String?
        var tafAgent: String?
        /// The tafs cloud id of the taf a result is the next version of (`taf.improves`), as the
        /// iPad's `SetupComponent.Taf.improves`: an improvement, never a new taf.
        var improves: String?
        /// The rules notice a `confirm` agrees to (`agrees`: the notice's id, docs/coach.md): its Agree only counts after
        /// the person read those rules, so its Agree is drawn only under that notice (`Page.mayAgree`).
        var agrees: String?
        /// How many rules a rules `notice` carries (`rules`, tafs cloud's, never drawn): nil when it carries none, or none
        /// that reads as a list. Its Agree stands only when its text has a row for each (`Page.mayAgree`).
        var ruleCount: Int?
        /// A rules `notice`'s rows, KIFF's own (the seat, docs/coach.md "The rules the owner agreed"): each Card its rules
        /// make, as KIFF's preview words it (`cards[].lines`), under `card_title`. Coach's `text` is the lead-in only. Nil
        /// when KIFF couldn't word them (`lines_error`), sent none, or left a Card without a line: then no Agree under it.
        var noticeRows: [RuleRows]?
        var cardTitle: String?
        /// KIFF's rows under one of the notice's rules: the rule's heading (`rules[i].title`, nil for the Cards under no
        /// rule) and KIFF's lines for the Cards under it, in KIFF's order. As the iPhone's `RuleRows` and Android's.
        struct RuleRows: Equatable {
            let title: String?
            let lines: [String]
        }
        /// On a `confirm` that asks for an Agree, tafs cloud's verdict on whether it takes that Agree (`agreeable`): a lock
        /// of its own over this Mac's (`Page.mayAgree`). Agree only where it's `true`: false, a value that isn't a Boolean,
        /// or none at all offers no Agree, as on the iPhone and Android.
        var agreeable: Bool?

        /// Served words as this Mac draws them: direction marks and every character that draws nothing (`DoorCase.hidden`)
        /// out, a control a space, trimmed; nil when nothing is left, or only B2i's characters and spaces
        /// (`DoorCase.blankAlone`), so a Card line or rule title of only those is no row and no heading. As the iPhone's
        /// `TafsCloud.Handling.shown`.
        static func served(_ text: String?) -> String? {
            guard let text else { return nil }
            var kept = String.UnicodeScalarView()
            for scalar in CallNames.visible(text).unicodeScalars where !DoorCase.hidden(scalar.value) { kept.append(scalar) }
            let shown = String(kept).trimmingCharacters(in: .whitespacesAndNewlines)
            return DoorCase.blankAlone(shown) ? nil : shown
        }
        /// Whether tafs cloud served KIFF's rows at all (`cards` or `lines_error`): until it does, today's check stands.
        var servesRows = false
        /// The digest of those rows (`rows_digest`), which an Agree names so tafs cloud checks the rows agreed to are the
        /// ones it rebuilds. Nil: no Agree over KIFF's rows.
        var rowsDigest: String?
        /// What changed, in the owner's language (`taf.note`), on an improvement.
        var tafNote: String?
        /// What came of a hand-over, once tafs cloud answered it.
        var outcome: Outcome?
        /// The tools a hand-over lists, in KIFF's words for them.
        var tools: [String] = []
        /// On an approval whose connection is already made: tafs cloud's line for it.
        var connectionWords: String?
        /// tafs cloud marks the card's connection made (`connection.done`), with words or not:
        /// planque shows it connected, so its sign-in finished (`ConnectReceipt`).
        var connected = false
        /// A sign-in's app, as tafs cloud names it ("Google Sheets"); nil when it names none.
        var service: String?
        /// A card's note under its words, as Coach wrote it.
        var note: String?
        /// A card's own words for its yes and its no, as tafs cloud sends them.
        var yes: String?
        var no: String?
        /// tafs cloud's words for a sign-in wider than the job (`wider: {words}`, in the reader's
        /// language, as sent): the app's sign-in can't be narrowed to what the taf uses, so it asks
        /// for more access than the job. Drawn above an approval's or a sign-in's buttons, as the
        /// iPad's `SetupComponent.widerWords`. None when tafs cloud doesn't say, says it blank, or
        /// in another shape: that is no line, never a card unread.
        var widerWords: String?
        /// A questions card's questions, each Coach's own (`Question`). A card whose questions, or
        /// any one of them, don't read isn't read at all, as the iPad's `LenientShown`.
        var questions: [Question] = []
        /// planque's grant an approval or a sign-in asks about (`grant`), as the iPad's
        /// `SetupComponent.grant`: what a newer request for the same connection is known by.
        var grant: String? = nil
        /// KIFF's draft of the taf's Cards an approval signs (`draft`), as the iPad's
        /// `SetupComponent.draft`: read from KIFF by this id (`AccountClient.draft(id:)`).
        var draft: String? = nil
        /// The draft's version tafs cloud read when it gave a no-app approval its words (`draft_version`), as the iPad's
        /// `SetupComponent.draftVersion`: such a card is approved only at that version (`SetupApproval.noAppApprovable`).
        var draftVersion: String? = nil
        /// A door card's taf and its draft (Coach's `taf_door_api`: `taf_id`, `draft_id`), as the iPad's
        /// `SetupComponent.tafID` and `draftID`: the draft is read from tafs cloud by them, since the card carries no
        /// words of Coach's.
        var doorTaf: String? = nil
        var doorDraftID: String? = nil
        /// tafs cloud's mark of what an approval's fingerprint covers (`signs`), as the iPad's
        /// `SetupComponent.Signs`; nil from a tafs cloud that doesn't say.
        var signs: Signs? = nil
        /// tafs cloud ended its request (`ended`): what it asked is over, though the chat goes on. Its words say so, and `again`
        /// asks anew where it can be; nothing on it is answered any more, here or on any app. Nil while it stands.
        var ended: Ended? = nil
        struct Ended: Equatable {
            let words: String
            /// Its button and the message it sends to Coach; none where it can't be asked again (its person turned it down).
            var again: (button: String, ask: String)?
            static func == (a: Ended, b: Ended) -> Bool { a.words == b.words && a.again?.button == b.again?.button && a.again?.ask == b.again?.ask }
        }
        /// An approval's answer as tafs cloud stores it, settled and in no language (`answer.answer`):
        /// `approved`, `already approved`, `connected`, `declined` or `failed: <why>`, as the iPad's
        /// `CardAnswer.answer`. Nil from a tafs cloud that doesn't send it.
        var stored: String? = nil
        /// When the card's question ends (`expires`), as the iPad's `SetupComponent.expires`; read apart, so a bad time is
        /// none and never the card unread.
        var expires: Date? = nil
        /// An app event card's dial version and stop (`version`, `trigger`), with its taf (`taf_id`, read as `doorTaf`).
        var eventVersion: Int? = nil
        var eventTrigger: String? = nil
        /// A proposed phone line's card (`phone_line`), tafs cloud's own: its words and where it opens, as the iPad's
        /// `SetupComponent.phoneLine` and Android's. Nil for another kind, or when its title or line isn't whole: no card then,
        /// never one in the app's own words.
        var phoneLine: PhoneLine? = nil

        /// tafs cloud's phone-line card. `taf` is the taf whose Setup › Starts when its button opens, read only from a route
        /// this app knows (`taf/{taf}/setup/starts-when`); none once the line was claimed or the offer lapsed, or for a route
        /// of another shape, so no button then.
        struct PhoneLine: Equatable {
            let title: String
            let line: String
            var open: String?
            var taf: String?

            /// The taf a route names, when it's the doors step's route (app/routes.json): one id, nothing after it.
            static func taf(route: String?) -> String? {
                guard let route = route?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
                let parts = route.split(separator: "/", omittingEmptySubsequences: false)
                guard parts.count == 4, parts[0] == "taf", !parts[1].isEmpty, parts[2] == "setup", parts[3] == "starts-when" else { return nil }
                return String(parts[1])
            }
        }

        /// tafs cloud's mark on an approval (`signs`), read leniently as the iPad's
        /// `SetupComponent.Signs`: a field of another shape is none, never the card unread.
        struct Signs: Equatable {
            /// The taf's Card is in this fingerprint; nil when tafs cloud didn't say.
            var card: Bool?
            /// The Card section's heading when it isn't: "Its Card: you approve it next".
            var words: String?
            /// `tap` or `fingerprint`, as tafs cloud decides Approve; nil when it didn't say.
            var takes: String?
            /// The Card isn't signed by this approval: it comes next.
            var cardNext: Bool { card == false }
        }

        /// A hand-over's outcome (`answer.outcome`): the taf made, the version it became, why it
        /// failed, or the plan it needs.
        struct Outcome: Equatable {
            var tafID: String?
            var version: Int?
            var failed: String?
            var planNeeded: String?
        }

        struct PlanStep: Equatable {
            let label: String
            /// pending, active, done, failed or skipped.
            let status: String
        }

        var isPlan: Bool { type == "steps" && !plan.isEmpty }
        var isHandOver: Bool { type == "result" && tafName != nil }
        /// A result that is a taf's next version, as the iPad's `result(_:)` tells them apart
        /// (`c.taf?.improves != nil`, SetupChatView.swift:1376-1378): drawn as the new version's card.
        var isImprovement: Bool { type == "result" && improves != nil }

        /// What became of an improvement, from tafs cloud's answer to it, as the iPad's
        /// `SetupThread.improvement` (SetupComponent.swift:464-478): the version made, why none was
        /// (Coach hears it from tafs cloud), or not answered yet.
        enum Improvement: Equatable {
            case made(Int)
            case failed(String)
            case preparing
        }

        var improvement: Improvement {
            if let why = outcome?.failed { return .failed(why) }
            if let n = outcome?.version { return .made(n) }
            return .preparing
        }

        /// The taf an improvement is the next version of, among those listed, as the iPad's
        /// `improvedTaf` (AppModel.swift:9807-9811): the one tafs cloud knows by `improves`, else
        /// the one whose agent it names, else the result's own taf's agent. Nil when none is listed.
        func improvedTaf(in tafs: [Home.Taf]) -> Home.Taf? {
            if let improves {
                if let taf = tafs.first(where: { $0.tafID == improves }) { return taf }
                if let taf = tafs.first(where: { $0.id == improves }) { return taf }
            }
            return tafAgent.flatMap { agent in tafs.first { $0.id == agent } }
        }

        /// tafs cloud's why for a version not made, without its own ending, as the iPad's
        /// `SetupThread.notImproved` trims it before the shared line adds one.
        static func notImprovedWhy(_ why: String) -> String {
            why.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        }

        /// A hand-over's tools in words, as the iPad's `KIFFMapping.toolWords`, never a tool's
        /// own name ("list_emails" is "list emails").
        var toolWords: [String] { tools.map(CallNames.toolWords) }

        /// How a card is drawn once it is answered, as the iPad's: an approval approved or
        /// declined folds to one line with a ⌄ that opens it again (`SetupApproval`,
        /// SetupChatView.swift:1513-1530); a choice, a sign-in and questions fold to one line
        /// (`OutcomeLine`, :1302, :1335, QuestionsCard.swift:18). A plan, a note, a hand-over, a
        /// card with no answer the person chose, are drawn whole.
        enum Fold: Equatable {
            case whole
            case line
            case opens
        }

        var fold: Fold {
            switch type {
            case "approval": return answered != nil ? .opens : .whole
            case "questions": return answerState == "answered" ? .line : .whole
            // A plan, a note, a hand-over and a taf's ask show what they are, answered or not.
            case "steps", "notice", "result", "ask_coach", "ask_taf": return .whole
            default: return answered != nil ? .line : .whole
            }
        }
        /// A taf's card handing a setting to Coach (`ask_coach`), as the iPad's `AskCoachCard`
        /// (TafsCloud.swift:1178-1195): the person's request in the taf's words, which Ask Coach
        /// writes into Coach's box on that taf. Nil for any other card, or one with no words.
        var askCoach: String? { type == "ask_coach" ? text : nil }
        /// Coach handing the person's words to one taf (`ask_taf {taf_id, text}`): its button opens that taf's own chat with
        /// them in its box, and sends nothing. One that names no taf keeps its words, and says its taf is gone. Nil for any
        /// other card, or one with no words.
        var askTaf: (taf: String?, text: String)? {
            guard type == "ask_taf", let text, !text.isEmpty else { return nil }
            return (doorTaf, text)
        }
        /// An app event card (`app_event`): the taf, the live dial's version it was shown for and the stop it names, as the
        /// iPad's `AppEventCard`. Nil for any other card, or one missing any of them.
        var appEvent: AppEvent? {
            guard type == "app_event", let doorTaf, let eventVersion, let eventTrigger else { return nil }
            return AppEvent(taf: doorTaf, version: eventVersion, trigger: eventTrigger)
        }
        struct AppEvent: Hashable {
            let taf: String
            let version: Int
            let trigger: String
        }
        /// A door Coach drafted (its `taf_door_api` tool), served as a `door` card with its taf and draft, as the iPad's
        /// `case .door`: nil otherwise.
        var door: (taf: String, draft: String)? {
            guard type == "door", let doorTaf, let doorDraftID else { return nil }
            return (doorTaf, doorDraftID)
        }
        var planDone: Int { plan.filter { $0.status == "done" }.count }

        /// A taf's own question to the person its run acts for (kiff/agents' `ask_owner`; kiff/tafs `docs/chat.md` "A taf's
        /// question"): its words and the taf's own choices. Words, never an approval: a typed reply in its chat answers it too.
        var isQuestion: Bool { type == "ask_owner" }
        /// Coach's dial draft for a taf (`knob`, with `taf_id` and `version`), as the iPad's `KnobDraftCard`: nil otherwise.
        var knobDraft: (taf: String, version: Int)? {
            guard type == "knob", let doorTaf, let eventVersion else { return nil }
            return (doorTaf, eventVersion)
        }
        /// Waits on the person: one tafs cloud marks so, or a taf's question not answered yet.
        var waitsForPerson: Bool { (waits == "owner" || isQuestion) && answerState == nil && ended == nil }
        /// A choice between a few answers, which grants nothing: the only kind answered here. A taf's question with its own
        /// choices is one.
        var isChoice: Bool { (type == "confirm" || isQuestion) && !options.isEmpty }
        /// A card whose answer is a signature: approving a connection or a Card.
        var grants: Bool { type == "approval" || type == "sign_in" }
        /// A card drawn as what it asks, with its pills or "Needs you · a question": a card with
        /// words or an answer, never a drive's. A drive card is Coach asking to drive the phone's
        /// own screen, approved only there (docs/drive.md): never a question to this Mac.
        var drawsAsChoice: Bool {
            Self.drawnAsChoice.contains(type) && (title != nil || text != nil || waitsForPerson || answered != nil)
        }
        /// The kinds drawn as what they ask, past the cards drawn by their own kind above: a choice, a taf's question, and a
        /// result that's neither a hand-over nor a new version. A kind this app doesn't know is never drawn as a choice
        /// without its answer: it says where it can be answered instead (`isOtherKind`).
        static let drawnAsChoice: Set<String> = ["confirm", "ask_owner", "result"]
        /// Every kind this app knows, whether or not a given card of it draws. Any other is a card a newer tafs draws.
        static let known: Set<String> = ["steps", "notice", "confirm", "questions", "approval", "sign_in", "result", "knob",
                                         "drive", "door", "app_event", "ask_coach", "ask_taf", "ask_owner", "phone_line"]
        /// A card of a kind this app doesn't know, still unanswered: it says to open it on another device or update the app,
        /// as the iPad's `SetupComponent.Kind.other` and Android's unknown card do, never left out in silence.
        var isOtherKind: Bool { !type.isEmpty && !Self.known.contains(type) && answerState == nil && answered == nil }
    }

    /// The taf's question a typed line answers, as the iPad's `openQuestionAbove`: walking back from the input past the person's
    /// own lines, the first thing the taf drew, where it's its question still waiting and the thread named its run. A message,
    /// card, held call or anything else of the taf's after it, or a question answered or with no run, is none.
    static func openQuestionAbove(_ items: [Item]) -> ChatTarget.Answers? {
        let tafs = items.last { item in
            if case .message(let m, _) = item, m.from == "owner" { return false }
            return true
        }
        guard case .card(let card, _)? = tafs, card.isQuestion, card.waitsForPerson, let run = card.run, !run.isEmpty else { return nil }
        return ChatTarget.Answers(run: run, card: card.id)
    }

    enum Item: Identifiable, Equatable {
        case message(Message, position: Int)
        /// A card that waits for an answer (`owner`), or that tafs cloud answers (`service`).
        case card(Card, position: Int)
        /// A call KIFF held, at the point it was held. Only KIFF's keys: it is answered in Needs you.
        case held(exception: String, position: Int)
        /// A drive's end (`{type: "drive", drive: {…}}`): what Coach did on the phone, from tafs
        /// cloud's record, as the iPad's `SetupThread.Item.drive` (docs/drive.md).
        case drive(Drive, position: Int)
        /// Something this app doesn't draw yet (a kind it doesn't know).
        case other(type: String, position: Int)

        var id: Int {
            switch self {
            case .message(_, let p), .card(_, let p), .held(_, let p), .drive(_, let p), .other(_, let p): return p
            }
        }

        /// When it was shown, when tafs cloud says.
        var at: Date? {
            switch self {
            case .message(let message, _): return message.at
            case .card(let card, _): return card.at
            case .drive(let drive, _): return drive.at
            default: return nil
            }
        }
    }

    /// A drive's end in Coach's thread, as the iPad's `TafsCloud.DriveRecap`: the request, its steps
    /// from tafs cloud's record and why it ended. Coach drove the phone's screen; this Mac only shows
    /// what it did. One without its id or its request isn't drawn (`Item.other`), never the thread with it.
    struct Drive: Equatable {
        let id: String
        let task: String
        /// Why it ended (`owner_took_over`, `stopped`, …), and tafs cloud's words for it.
        var why: String?
        var words: String?
        var steps: [Step] = []
        var at: Date?

        /// One step: the app's line for it, and what it touched, in tafs cloud's words, with its taf.
        struct Step: Equatable {
            let line: String
            var touched: String?
            var taf: String?

            /// "Tapped Approve · Refunds · Chargebacks", as the iPad's `DriveRecapCard`.
            var shown: String {
                guard let touched else { return line }
                return [line, touched, taf].compactMap { $0 }.joined(separator: " · ")
            }
        }

        /// Why it ended, in words: tafs cloud's, as a sentence, else the app's for its reason, else
        /// "Coach stopped", as the iPad's `DriveRecapCard.words`.
        func ended(_ words: Words) -> String {
            if let w = self.words?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty {
                return Script.firstCapital(w, language: words.language)
            }
            if let why, Self.reasons.contains(why) { return words("drive.ended.\(why)") }
            return words("drive.ended.other")
        }

        /// The reasons the app has words for (docs/drive.md, "How a drive ends").
        static let reasons: Set<String> = ["owner_took_over", "left_app", "stopped", "locked", "signed_out", "halted", "done", "idle", "replaced"]
    }

    struct Page: Decodable, Equatable {
        let items: [Item]
        /// The taf is at work in this chat.
        let working: Bool
        /// Each run's result card no person's chat started (`results`, `TafResult`), one per id, oldest first.
        var results: [RunResult] = []
        /// The taf's running list (`handling`, `more`), only while its block's switch is on: nil draws nothing.
        var handling: Handling? = nil
        /// The running list's count and tafs cloud's line for it (`handling_count`): the chat's one line, which opens the
        /// full page (`HandlingPage`). Nil when it sends none, or one that isn't a count.
        var handlingCount: HandlingCount? = nil
        /// How the latest run ended when it finished with no answer while a call wasn't sent or its outcome isn't known
        /// (`ended: {run, words}`, kiff/tafs docs/chat.md): tafs cloud's words, drawn as served as the chat's last line, and
        /// only while the read has no `failed` and the taf isn't at work. Nil from a tafs cloud of before it.
        var ended: Ended? = nil
        /// How the latest run failed, with nothing to tell it (`failed: {run, code?, words}`, kiff/tafs docs/chat.md): tafs cloud's
        /// words in the person's language, drawn as the chat's last line, as the iPhone's `failedWords`. Its notes are no
        /// answer, so the line is all there is. Nil while the taf is at work, and from a tafs cloud of before it.
        var failed: Ended? = nil
        /// The run at work in this chat (`working: {session, run}`), the one a message written now steers. Nil in Coach's
        /// chat (a flag) or when nothing is at work.
        var workingRun: String? = nil
        /// What the person wrote to the latest run that it hasn't acted on, as tafs cloud keeps it (`steering`,
        /// kiff/tafs docs/chat.md "Writing while the taf works"). Nil from a tafs cloud of before it.
        var steering: Steering? = nil

        struct Ended: Equatable {
            let run: String
            let words: String
        }

        /// What the person wrote while the taf worked: what the run hasn't read yet (`untaken`), what waits in this chat to
        /// go once the taf is done (`held`), and what a stopped run never read (`not_sent`, with tafs cloud's why). Each part
        /// is read on its own: one that isn't readable is none, never the thread.
        struct Steering: Decodable, Equatable {
            struct Line: Equatable { let text: String; let at: String }
            struct NotSent: Equatable { let text: String; let at: String; let why: String }
            var untaken: [Line] = []
            var held: Line? = nil
            var notSent: [NotSent] = []
            var isEmpty: Bool { untaken.isEmpty && held == nil && notSent.isEmpty }

            init(untaken: [Line] = [], held: Line? = nil, notSent: [NotSent] = []) {
                self.untaken = untaken; self.held = held; self.notSent = notSent
            }

            private enum Keys: String, CodingKey { case untaken, held, notSent = "not_sent" }
            private struct Raw: Decodable {
                let text: String?; let at: String?; let why: String?
                var line: Line? {
                    guard let text, !HeldCall.showsNothing(text) else { return nil }
                    return Line(text: text, at: at ?? "")
                }
            }
            private struct Lenient: Decodable {
                let raw: Raw?
                init(from decoder: Decoder) throws { raw = try? Raw(from: decoder) }
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                untaken = ((try? c.decodeIfPresent([Lenient].self, forKey: .untaken)) ?? nil)?.compactMap { $0.raw?.line } ?? []
                held = ((try? c.decodeIfPresent(Lenient.self, forKey: .held)) ?? nil)?.raw?.line
                notSent = (((try? c.decodeIfPresent([Lenient].self, forKey: .notSent)) ?? nil) ?? []).compactMap { item in
                    guard let raw = item.raw, let line = raw.line, let why = raw.why,
                          !HeldCall.showsNothing(why) else { return nil }
                    return NotSent(text: line.text, at: line.at, why: why)
                }
            }
        }

        enum Keys: String, CodingKey { case items, working, results, handling, more, ended, failed, steering, handlingCount = "handling_count" }
        enum WorkingKeys: String, CodingKey { case session, run }
        enum EndedKeys: String, CodingKey { case run, words }

        init(items: [Item], working: Bool, results: [RunResult] = []) { self.items = items; self.working = working; self.results = results }

        /// tafs cloud's order, with the iPad's one exception (`SetupThread.items`, kiff/tafs#58 and #423), as Android,
        /// Windows and Linux draw it: a card that waits (on the person or a service) comes after what Coach wrote with it, up to the
        /// person's next message (Coach's lines of its own session only), so its words lead to the card. Only a waiting card
        /// with its own time moves, and only forward: an answered card, one that waits for no one, and anything with no
        /// time keep tafs cloud's order. Positions (the items' ids) don't change.
        static func placed(_ items: [Item]) -> [Item] {
            // A card that waits, on the person or a service (any `waits`), with no answer yet, as the iPad and Android read it.
            func waiting(_ card: Card) -> Bool { !(card.waits ?? "").isEmpty && card.answered == nil && card.answerState == nil }
            // Each moving card's anchor, by its index in the served list: the last of Coach's lines of its own session, at or
            // after the card, before the person's next message. Only forward.
            var anchored: [Int: [Int]] = [:]
            var moved = Set<Int>()
            for (index, item) in items.enumerated() {
                guard case .card(let card, _) = item, let shown = card.at, waiting(card) else { continue }
                let nextOwner = items.lazy.compactMap { i -> Date? in
                    if case .message(let m, _) = i, m.from == "owner", let t = m.at, t > shown { return t } else { return nil }
                }.min() ?? .distantFuture
                guard let anchor = items.lastIndex(where: { i in
                    guard case .message(let m, _) = i, m.from == "taf", let t = m.at else { return false }
                    return t >= shown && t < nextOwner && m.session == card.session
                }), anchor > index else { continue }
                anchored[anchor, default: []].append(index)
                moved.insert(index)
            }
            guard !moved.isEmpty else { return items }
            // Everything else in tafs cloud's order; the cards that moved after their anchor, in their own served order.
            var out: [Item] = []
            for (index, item) in items.enumerated() where !moved.contains(index) {
                out.append(item)
                for card in anchored[index] ?? [] { out.append(items[card]) }
            }
            return out
        }
        /// A new conversation, before its first message: nothing to read yet.
        static let empty = Page(items: [], working: false)
        enum ItemKeys: String, CodingKey { case type, message, card, held, drive }
        enum DriveKeys: String, CodingKey { case id, task, why, words, steps, at }
        enum DriveStepKeys: String, CodingKey { case line, touched }
        enum TouchedKeys: String, CodingKey { case words, taf }
        enum MessageKeys: String, CodingKey { case id, at, from, kind, text, work, session, attachments, delivered, counted, refused, spoken }
        enum RefusedKeys: String, CodingKey { case words, why, next }
        /// A card item is `{key, session, answer?, component: {…}}`: what the agent showed is
        /// under `component`, what tafs cloud keeps about it beside it.
        enum CardKeys: String, CodingKey { case key, session, run, answer, component, at }
        enum ComponentKeys: String, CodingKey { case id, type, title, text, options, waits, steps, line, tone, taf, tools, connection, service, note, yes, no, questions, wider, grant, draft, signs, agrees, rules, version, trigger, expires, route, words, cards, tafID = "taf_id", draftID = "draft_id", draftVersion = "draft_version",
                                                      cardTitle = "card_title", linesError = "lines_error", rowsDigest = "rows_digest", agreeable, ended }
        private struct NoticeCard: Decodable { var lines: [String]?; var rule: Int? }
        /// A rule read only for its heading: one that doesn't read, or has none, is a rule with no heading.
        private struct RuleHeading: Decodable {
            var title: String?
            init(from decoder: Decoder) throws {
                struct Shape: Decodable { var title: String? }
                title = (try? Shape(from: decoder))?.title
            }
        }
        enum PlanKeys: String, CodingKey { case label, status }
        enum TafKeys: String, CodingKey { case name, agent, improves, note }
        enum OutcomeKeys: String, CodingKey { case tafID = "taf_id", version, failed, planNeeded = "plan_needed" }
        enum ConnectionKeys: String, CodingKey { case done, words }
        enum WiderKeys: String, CodingKey { case words }
        enum PhoneLineKeys: String, CodingKey { case title, line, open }
        enum SignsKeys: String, CodingKey { case card, words, takes }
        enum RequestEndedKeys: String, CodingKey { case words, again }
        enum AgainKeys: String, CodingKey { case words, ask }
        enum AgainWordsKeys: String, CodingKey { case button }
        enum WorkKeys: String, CodingKey { case ms, steps }
        enum WorkStepKeys: String, CodingKey { case words, failed, error, why, notMade = "not_made" }
        enum OptionKeys: String, CodingKey { case label, value }
        enum AnswerKeys: String, CodingKey { case words, state, by, outcome, answer, takenBack = "taken_back" }
        enum HeldKeys: String, CodingKey { case exception }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            // Coach's chat serves a flag; a taf's conversation serves the run at work (`{session, run}`) or null.
            if let flag = (try? c.decodeIfPresent(Bool.self, forKey: .working)) ?? nil {
                working = flag
            } else {
                working = c.contains(.working) && !((try? c.decodeNil(forKey: .working)) ?? true)
                workingRun = (try? c.nestedContainer(keyedBy: WorkingKeys.self, forKey: .working))
                    .flatMap { (try? $0.decodeIfPresent(String.self, forKey: .run)) ?? nil }
                    .flatMap { $0.isEmpty ? nil : $0 }
            }
            steering = ((try? c.decodeIfPresent(Steering.self, forKey: .steering)) ?? nil).flatMap { $0.isEmpty ? nil : $0 }
            // The ordered list must be there: an answer without it is unreadable.
            var list = try c.nestedUnkeyedContainer(forKey: .items)
            var items: [Item] = []
            while !list.isAtEnd {
                let position = items.count
                guard let item = try? list.nestedContainer(keyedBy: ItemKeys.self) else { _ = try? list.decode(Skipped.self); continue }
                let type = ((try? item.decodeIfPresent(String.self, forKey: .type)) ?? nil) ?? ""
                switch type {
                case "message":
                    guard let m = try? item.nestedContainer(keyedBy: MessageKeys.self, forKey: .message),
                          let from = try? m.decode(String.self, forKey: .from), Message.senders.contains(from),
                          let text = try? m.decode(String.self, forKey: .text) else { continue }
                    let at = ((try? m.decodeIfPresent(String.self, forKey: .at)) ?? nil).flatMap(Thread.time)
                    var work: Work?
                    if let w = try? m.nestedContainer(keyedBy: WorkKeys.self, forKey: .work), let ms = try? w.decode(Int.self, forKey: .ms), ms >= 0 {
                        var steps: [Work.Step] = []
                        if var list = try? w.nestedUnkeyedContainer(forKey: .steps) {
                            while !list.isAtEnd {
                                guard let step = try? list.nestedContainer(keyedBy: WorkStepKeys.self) else { _ = try? list.decode(Skipped.self); continue }
                                // A step is shown by tafs cloud's words for it, never by its tool's name.
                                guard let words = (try? step.decodeIfPresent(String.self, forKey: .words)) ?? nil,
                                      !HeldCall.showsNothing(words) else { continue }
                                let failed = ((try? step.decodeIfPresent(Bool.self, forKey: .failed)) ?? nil) ?? ((try? step.decodeIfPresent(Bool.self, forKey: .error)) ?? nil) ?? false
                                steps.append(Work.Step(words: words, failed: failed, why: (try? step.decodeIfPresent(String.self, forKey: .why)) ?? nil,
                                                       notMade: ((try? step.decodeIfPresent(Bool.self, forKey: .notMade)) ?? nil) ?? false))
                            }
                        }
                        work = Work(ms: ms, steps: steps)
                    }
                    // A refused connection, as the iPad's `Refused`: kept only when some line of it says something.
                    var refused: Message.Refused?
                    if let r = try? m.nestedContainer(keyedBy: RefusedKeys.self, forKey: .refused) {
                        let read = Message.Refused(words: ((try? r.decodeIfPresent(String.self, forKey: .words)) ?? nil) ?? "",
                                                   why: Message.line((try? r.decodeIfPresent(String.self, forKey: .why)) ?? nil),
                                                   next: ((try? r.decodeIfPresent(String.self, forKey: .next)) ?? nil) ?? "")
                        refused = read.lines.isEmpty ? nil : read
                    }
                    // Only `true` is spoken; anything else, or none, is a typed message.
                    let spoken = ((try? m.decodeIfPresent(Bool.self, forKey: .spoken)) ?? nil) == true
                    items.append(.message(Message(id: (try? m.decodeIfPresent(String.self, forKey: .id)) ?? nil, at: at,
                                                  from: Message.sender(from, spoken: spoken),
                                                  kind: ((try? m.decodeIfPresent(String.self, forKey: .kind)) ?? nil) ?? "message", text: text, work: work,
                                                  session: (try? m.decodeIfPresent(String.self, forKey: .session)) ?? nil,
                                                  // As the iPad's: the files read whole, or none.
                                                  attachments: ((try? m.decodeIfPresent([AttachmentRef].self, forKey: .attachments)) ?? nil) ?? [],
                                                  delivered: Message.line((try? m.decodeIfPresent(String.self, forKey: .delivered)) ?? nil),
                                                  counted: Message.line((try? m.decodeIfPresent(String.self, forKey: .counted)) ?? nil),
                                                  refused: refused),
                                          position: position))
                case "card":
                    guard let card = try? item.nestedContainer(keyedBy: CardKeys.self, forKey: .card),
                          let shown = try? card.nestedContainer(keyedBy: ComponentKeys.self, forKey: .component) else { continue }
                    func outer(_ key: CardKeys) -> String? {
                        guard let value = (try? card.decodeIfPresent(String.self, forKey: key)) ?? nil, !HeldCall.showsNothing(value) else { return nil }
                        return value
                    }
                    func text(_ key: ComponentKeys) -> String? {
                        // Words that draw nothing (`HeldCall.showsNothing`) are none, so no option, title or line is drawn blank.
                        guard let value = (try? shown.decodeIfPresent(String.self, forKey: key)) ?? nil, !HeldCall.showsNothing(value) else { return nil }
                        return value
                    }
                    guard let id = text(.id) ?? outer(.key) else { continue }
                    var options: [Card.Option] = []
                    if var list = try? shown.nestedUnkeyedContainer(forKey: .options) {
                        while !list.isAtEnd {
                            guard let option = try? list.nestedContainer(keyedBy: OptionKeys.self) else { _ = try? list.decode(Skipped.self); continue }
                            // An option with no value can't be answered, and one with no label can't be read.
                            guard let label = try? option.decode(String.self, forKey: .label), let value = try? option.decode(String.self, forKey: .value),
                                  !HeldCall.showsNothing(label), !value.isEmpty else { continue }
                            options.append(Card.Option(label: label, value: value))
                        }
                    }
                    // tafs cloud's answer, as the iPad's `CardAnswer` (TafsCloud.swift:1796-1802): a
                    // `state`, `words` or `by` that isn't text leaves the card unanswered; a missing
                    // `state` is "answered", missing `words` are none. It's shown as answered only
                    // when the person chose one, as on the iPad.
                    var state: String?
                    var words: String?
                    var answer: KeyedDecodingContainer<AnswerKeys>?
                    if let recorded = try? card.nestedContainer(keyedBy: AnswerKeys.self, forKey: .answer) {
                        do {
                            let readState = try recorded.decodeIfPresent(String.self, forKey: .state)
                            let readWords = try recorded.decodeIfPresent(String.self, forKey: .words)
                            _ = try recorded.decodeIfPresent(String.self, forKey: .by)
                            state = readState ?? "answered"
                            words = readWords ?? ""
                            answer = recorded
                        } catch {
                            // One of the three isn't text: no answer is read, its outcome neither.
                        }
                    }
                    let answered = state == "answered" ? words.flatMap { HeldCall.showsNothing($0) ? nil : $0 } : nil
                    var made = Card(key: outer(.key) ?? id, id: id, type: text(.type) ?? "", session: outer(.session), title: text(.title),
                                    text: text(.text), options: options, waits: text(.waits), answerState: state, answered: answered)
                    made.run = outer(.run)
                    if var list = try? shown.nestedUnkeyedContainer(forKey: .steps) {
                        while !list.isAtEnd {
                            guard let step = try? list.nestedContainer(keyedBy: PlanKeys.self) else { _ = try? list.decode(Skipped.self); continue }
                            guard let label = try? step.decode(String.self, forKey: .label), !label.isEmpty else { continue }
                            made.plan.append(Card.PlanStep(label: label, status: ((try? step.decodeIfPresent(String.self, forKey: .status)) ?? nil) ?? "pending"))
                        }
                    }
                    if let answer, (try? answer.decodeIfPresent(Bool.self, forKey: .takenBack)) == true {
                        made.takenBack = true
                        if let said = words, !HeldCall.showsNothing(said) { made.takenBackWords = said }
                    }
                    made.at = outer(.at).flatMap(Thread.time)
                    // A card's questions read whole, as the iPad's `SetupComponent`: when they, or any
                    // one of them, don't read, the card isn't read (`LenientShown`, TafsCloud.swift:1812-1814).
                    if shown.contains(.questions), (try? shown.decodeNil(forKey: .questions)) != true {
                        guard let questions = try? shown.decode([Card.Question].self, forKey: .questions) else { continue }
                        made.questions = questions
                    }
                    made.planLine = text(.line)
                    made.tone = text(.tone)
                    made.service = text(.service)
                    made.note = text(.note)
                    made.yes = text(.yes)
                    made.agrees = text(.agrees)
                    made.agreeable = (try? shown.decodeIfPresent(Bool.self, forKey: .agreeable)) ?? nil
                    // Only the count is read: a rule's content is tafs cloud's, and what the person reads is the text.
                    made.ruleCount = (try? shown.decode([JSONValue].self, forKey: .rules))?.count
                    if made.type == "notice" {
                        made.cardTitle = text(.cardTitle)
                        made.servesRows = shown.contains(.cards) || shown.contains(.linesError)
                        made.rowsDigest = text(.rowsDigest)
                        // Rows stand only over a rules list (tafs cloud serves them only over one), with their digest, and
                        // with no `lines_error` of any kind (an empty or non-text one holds them back too), as on the iPhone.
                        let linesErrorSent = shown.contains(.linesError) && (try? shown.decodeNil(forKey: .linesError)) != true
                        if !linesErrorSent, made.rowsDigest != nil, made.ruleCount != nil, let cards = try? shown.decode([NoticeCard].self, forKey: .cards), !cards.isEmpty {
                            // KIFF's lines as served words are drawn (`Card.served`): a line left with nothing is dropped; a
                            // Card with none holds Agree back.
                            func shownLines(_ card: NoticeCard) -> [String] { (card.lines ?? []).compactMap(Card.served) }
                            if !cards.contains(where: { shownLines($0).isEmpty }) {
                                // Under each rule's heading, in the rules' order; then the Cards under no rule (or a rule the
                                // notice lacks), with no heading. Every Card served is drawn once.
                                let titles = ((try? shown.decode([RuleHeading].self, forKey: .rules)) ?? []).map { Card.served($0.title) }
                                var groups = titles.indices.compactMap { i -> Card.RuleRows? in
                                    let under = cards.filter { $0.rule == i }.flatMap(shownLines)
                                    return under.isEmpty ? nil : Card.RuleRows(title: titles[i], lines: under)
                                }
                                let loose = cards.filter { $0.rule.map { !titles.indices.contains($0) } ?? true }.flatMap(shownLines)
                                if !loose.isEmpty { groups.append(Card.RuleRows(title: nil, lines: loose)) }
                                made.noticeRows = groups
                            }
                        }
                    }
                    made.no = text(.no)
                    if let taf = try? shown.nestedContainer(keyedBy: TafKeys.self, forKey: .taf) {
                        func named(_ key: TafKeys) -> String? { ((try? taf.decodeIfPresent(String.self, forKey: key)) ?? nil).flatMap { $0.isEmpty ? nil : $0 } }
                        made.tafName = named(.name)
                        made.tafAgent = named(.agent)
                        // As the iPad's `SetupComponent.Taf`: an improvement names the taf it
                        // makes the next version of, and what changed.
                        made.improves = named(.improves)
                        made.tafNote = ((try? taf.decodeIfPresent(String.self, forKey: .note)) ?? nil)
                            .flatMap { HeldCall.showsNothing($0) ? nil : $0 }
                    }
                    if let o = try? answer?.nestedContainer(keyedBy: OutcomeKeys.self, forKey: .outcome) {
                        var outcome = Card.Outcome()
                        outcome.tafID = (try? o.decodeIfPresent(String.self, forKey: .tafID)) ?? nil
                        outcome.version = (try? o.decodeIfPresent(Int.self, forKey: .version)) ?? nil
                        outcome.failed = (try? o.decodeIfPresent(String.self, forKey: .failed)) ?? nil
                        struct Needed: Decodable { let words: String? }
                        outcome.planNeeded = ((try? o.decodeIfPresent(Needed.self, forKey: .planNeeded)) ?? nil)?.words
                        made.outcome = outcome
                    }
                    made.tools = (((try? shown.decodeIfPresent([String].self, forKey: .tools)) ?? nil) ?? []).filter { !$0.isEmpty }
                    if let connection = try? shown.nestedContainer(keyedBy: ConnectionKeys.self, forKey: .connection),
                       ((try? connection.decodeIfPresent(Bool.self, forKey: .done)) ?? nil) == true {
                        made.connected = true
                        made.connectionWords = ((try? connection.decodeIfPresent(String.self, forKey: .words)) ?? nil).flatMap { HeldCall.showsNothing($0) ? nil : $0 }
                    }
                    // Read leniently, as the iPad's `SetupComponent.Wider`: a mark of another shape,
                    // or blank words, is no mark, and the card reads as before.
                    if let wider = try? shown.nestedContainer(keyedBy: WiderKeys.self, forKey: .wider) {
                        made.widerWords = ((try? wider.decodeIfPresent(String.self, forKey: .words)) ?? nil)
                            .flatMap { HeldCall.showsNothing($0) ? nil : $0 }
                    }
                    made.grant = text(.grant)
                    made.draft = text(.draft)
                    made.draftVersion = text(.draftVersion)
                    made.doorTaf = text(.tafID)
                    made.doorDraftID = text(.draftID)
                    made.eventVersion = (try? shown.decodeIfPresent(Int.self, forKey: .version)) ?? nil
                    made.eventTrigger = text(.trigger)
                    // As the iPad's `SetupComponent.Signs`: lenient, a field of another shape is none.
                    if let signs = try? shown.nestedContainer(keyedBy: SignsKeys.self, forKey: .signs) {
                        made.signs = Card.Signs(card: (try? signs.decodeIfPresent(Bool.self, forKey: .card)) ?? nil,
                                                words: ((try? signs.decodeIfPresent(String.self, forKey: .words)) ?? nil)
                                                    .flatMap { HeldCall.showsNothing($0) ? nil : $0 },
                                                takes: (try? signs.decodeIfPresent(String.self, forKey: .takes)) ?? nil)
                    }
                    // Its request ended (`ended`): its words, and Ask again where it can be; words that show nothing are no end.
                    if let ended = try? shown.nestedContainer(keyedBy: RequestEndedKeys.self, forKey: .ended) {
                        func said(_ raw: String?) -> String? { raw.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty || HeldCall.showsNothing($0) ? nil : $0 } }
                        if let words = said((try? ended.decodeIfPresent(String.self, forKey: .words)) ?? nil) {
                            var again: (button: String, ask: String)?
                            if let a = try? ended.nestedContainer(keyedBy: AgainKeys.self, forKey: .again),
                               let ask = said((try? a.decodeIfPresent(String.self, forKey: .ask)) ?? nil),
                               let w = try? a.nestedContainer(keyedBy: AgainWordsKeys.self, forKey: .words),
                               let button = said((try? w.decodeIfPresent(String.self, forKey: .button)) ?? nil) {
                                again = (button, ask)
                            }
                            made.ended = Card.Ended(words: words, again: again)
                        }
                    }
                    // The settled answer, as the iPad's `CardAnswer.answer`: text, or none.
                    made.expires = text(.expires).flatMap(Thread.time)
                    // tafs cloud's phone-line card, as the iPad's: each word read apart, without direction characters.
                    if made.type == "phone_line", let said = try? shown.nestedContainer(keyedBy: PhoneLineKeys.self, forKey: .words) {
                        func word(_ key: PhoneLineKeys) -> String? {
                            ((try? said.decodeIfPresent(String.self, forKey: key)) ?? nil)
                                .map { Record.visible($0).trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
                        }
                        if let title = word(.title), let line = word(.line) {
                            made.phoneLine = Card.PhoneLine(title: title, line: line, open: word(.open), taf: Card.PhoneLine.taf(route: text(.route)))
                        }
                    }
                    made.stored = ((try? answer?.decodeIfPresent(String.self, forKey: .answer)) ?? nil)
                        .flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) }
                    items.append(.card(made, position: position))
                case "held":
                    guard let held = try? item.nestedContainer(keyedBy: HeldKeys.self, forKey: .held),
                          let exception = try? held.decode(String.self, forKey: .exception) else { continue }
                    items.append(.held(exception: exception, position: position))
                case "drive":
                    guard let d = try? item.nestedContainer(keyedBy: DriveKeys.self, forKey: .drive),
                          let id = try? d.decode(String.self, forKey: .id),
                          let task = try? d.decode(String.self, forKey: .task) else {
                        // One that doesn't read stays a kind this app doesn't draw, never the thread unread.
                        items.append(.other(type: type, position: position)); continue
                    }
                    var steps: [Drive.Step] = []
                    if var list = try? d.nestedUnkeyedContainer(forKey: .steps) {
                        while !list.isAtEnd {
                            guard let step = try? list.nestedContainer(keyedBy: DriveStepKeys.self),
                                  let line = try? step.decode(String.self, forKey: .line) else { _ = try? list.decode(Skipped.self); continue }
                            let touched = try? step.nestedContainer(keyedBy: TouchedKeys.self, forKey: .touched)
                            // What it touched, as the iPad's `DriveTouched`: its words, and its taf only beside them.
                            let said: String? = try? touched?.decode(String.self, forKey: .words)
                            let taf: String? = said == nil ? nil : try? touched?.decodeIfPresent(String.self, forKey: .taf)
                            steps.append(Drive.Step(line: line, touched: said, taf: taf))
                        }
                    }
                    items.append(.drive(Drive(id: id, task: task, why: (try? d.decodeIfPresent(String.self, forKey: .why)) ?? nil,
                                              words: (try? d.decodeIfPresent(String.self, forKey: .words)) ?? nil, steps: steps,
                                              at: ((try? d.decodeIfPresent(String.self, forKey: .at)) ?? nil).flatMap(Thread.time)), position: position))
                default:
                    items.append(.other(type: type, position: position))
                }
            }
            self.items = Page.placed(items)
            // Read item by item: one that doesn't read is left out, never the thread.
            var read: [RunResult] = []
            if var list = try? c.nestedUnkeyedContainer(forKey: .results) {
                while !list.isAtEnd {
                    if let r = try? list.decode(RunResult.self) { read.append(r) } else { _ = try? list.decode(Skipped.self) }
                }
            }
            results = RunResult.unique(read)
            // The running list is its own block: a list that can't be read is no list, never a failed chat.
            if var list = try? c.nestedUnkeyedContainer(forKey: .handling) {
                var rows: [Handling.Row] = []
                while !list.isAtEnd {
                    if let served = try? list.decode(Handling.Served.self) {
                        if let row = served.row { rows.append(row) }
                    } else { _ = try? list.decode(Skipped.self) }
                }
                let more = max(0, ((try? c.decodeIfPresent(Int.self, forKey: .more)) ?? nil) ?? 0)
                handling = Handling(rows: rows, more: more)
            }
            handlingCount = ((try? c.decodeIfPresent(HandlingCount.Lenient.self, forKey: .handlingCount)) ?? nil)?.value
            // A run's end said in the thread: read leniently, and none while a run failed (`failed` served, not null) or
            // the taf is at work.
            let failedServed = c.contains(.failed) && !((try? c.decodeNil(forKey: .failed)) ?? false)
            if !working, failedServed, let f = try? c.nestedContainer(keyedBy: EndedKeys.self, forKey: .failed),
               let run = DoorCase.line((try? f.decodeIfPresent(String.self, forKey: .run)) ?? nil),
               let said = DoorCase.line((try? f.decodeIfPresent(String.self, forKey: .words)) ?? nil) {
                failed = Ended(run: run, words: said)
            }
            if !working, !failedServed, let e = try? c.nestedContainer(keyedBy: EndedKeys.self, forKey: .ended),
               let run = DoorCase.line((try? e.decodeIfPresent(String.self, forKey: .run)) ?? nil),
               let said = DoorCase.line((try? e.decodeIfPresent(String.self, forKey: .words)) ?? nil) {
                ended = Ended(run: run, words: said)
            }
        }

        private struct Skipped: Decodable {}

        /// Whether the thread has the message tafs cloud gave this id.
        func has(message id: String) -> Bool {
            items.contains { item in
                if case .message(let message, _) = item { return message.id == id }
                return false
            }
        }

        /// Whether the person's latest message in the thread is this text, sent at or after
        /// `since` (give or take a minute of clock difference): a first try that did arrive.
        /// Whether the person's words are in the thread, written at or after `since`: how a sent
        /// message tafs cloud gave no id for is found, as the iPad's `SentMessages.merge`.
        func hasPersons(_ text: String, since: Date) -> Bool {
            items.contains { item in
                guard case .message(let message, _) = item, message.fromPerson, let at = message.at else { return false }
                return message.text == text && at >= since
            }
        }

        func hasPersonsLast(_ text: String, since: Date, files: [String] = []) -> Bool {
            for item in items.reversed() {
                guard case .message(let message, _) = item, message.fromPerson else { continue }
                // Its files too: a message of files alone isn't taken for an earlier one.
                guard message.text.trimmingCharacters(in: .whitespacesAndNewlines) == text, message.attachments.map(\.id) == files,
                      let at = message.at else { return false }
                return at >= since.addingTimeInterval(-60)
            }
            return false
        }

        /// Whether the item at `index` starts a day, as the iPad's `ChatTime.startsDay`: the first item with a time, or the
        /// first on a later day than the last item before it that has one. An item with no time starts none, and neither
        /// does one `shown` leaves out, so a day's header sits on the first item drawn that day.
        func startsDay(at index: Int, calendar: Calendar, shown: (Item) -> Bool = { _ in true }) -> Bool {
            guard items.indices.contains(index), shown(items[index]), let at = items[index].at else { return false }
            guard let before = items[..<index].last(where: { $0.at != nil && shown($0) })?.at else { return true }
            return !calendar.isDate(at, inSameDayAs: before)
        }

        /// The cards in the chat, in its order.
        var cards: [Card] {
            items.compactMap { item in if case .card(let card, _) = item { return card } else { return nil } }
        }

        /// Whether a newer approval in the chat asks about the same connection, as the iPad's
        /// `SetupThread.replaced` (SetupComponent.swift:450-456, kiff/tafs#138): then this card is
        /// history, and never shows that connection's live state or its error. Newer is a later
        /// `at`, or a later place in the chat when either has none. A card with no grant never is,
        /// unless it didn't go through and a newer approval signed the same draft: then there's
        /// nothing left on it to approve or decline (as Linux's, kiff/tafs-linux#386).
        func replaced(_ card: Card) -> Bool {
            var failed = false
            if card.type == "approval", case .failed? = ApprovalLines.answer(card) { failed = true }
            guard card.grant != nil || (failed && card.draft != nil) else { return false }
            let placed = items.enumerated().compactMap { index, item -> (Int, Card)? in
                if case .card(let shown, _) = item { return (index, shown) } else { return nil }
            }
            guard let mine = placed.first(where: { $0.1.key == card.key }) else { return false }
            return placed.contains { index, other in
                guard other.id != card.id, other.type == "approval" else { return false }
                let sameConnection = card.grant != nil && other.grant == card.grant
                // Signed by tafs cloud's settled answer alone: "connected" is an app connected with its Card still a draft.
                let signedItsDraft = failed && card.draft != nil && other.draft == card.draft
                    && (other.stored == "approved" || other.stored == "already approved" || other.stored?.hasPrefix("already approved:") == true)
                guard sameConnection || signedItsDraft else { return false }
                if let at = other.at, let before = mine.1.at { return at > before }
                return index > mine.0
            }
        }

        /// An answer the person sent the old way, as a message, as the iPad's
        /// `SetupThread.Answer(_:)` (SetupComponent.swift:306-313): "[<type> <id>] <answer>".
        /// Nil for any other message.
        static func answerMessage(_ text: String) -> (type: String, id: String, text: String)? {
            guard text.hasPrefix("["), let close = text.firstIndex(of: "]") else { return nil }
            let head = text[text.index(after: text.startIndex)..<close].split(separator: " ", maxSplits: 1)
            guard head.count == 2, !head[0].isEmpty, !head[1].isEmpty, !head[1].contains(" ") else { return nil }
            return (String(head[0]), String(head[1]), text[text.index(after: close)...].trimmingCharacters(in: .whitespaces))
        }

        /// The person's answer to a card sent the old way, as the iPad's `SetupThread.answer(to:)`
        /// (SetupComponent.swift:330-339) when kiff/agents recorded none: the latest of their
        /// messages after the card, answering its type and id, that didn't fail. Nil when tafs
        /// cloud recorded an answer, or none was sent.
        func oldAnswer(_ card: Card) -> String? {
            guard card.answerState == nil,
                  let mine = items.firstIndex(where: { if case .card(let shown, _) = $0 { return shown.key == card.key } else { return false } })
            else { return nil }
            for item in items[(mine + 1)...].reversed() {
                guard case .message(let m, _) = item, m.fromPerson, let a = Self.answerMessage(m.text),
                      a.type == card.type, a.id == card.id, !a.text.hasPrefix("failed") else { continue }
                return a.text
            }
            return nil
        }

        /// How a drive card reads here, as the iPad's `DriveCard`: `declined` is Not now, any other answer
        /// is that Coach drove the app, and none is still asked, on the phone. This Mac never answers it.
        func drive(_ card: Card) -> DriveCard {
            let answer = card.stored ?? oldAnswer(card)
            if answer == "declined" { return .declined }
            if answer != nil || card.answerState == "answered" { return .drove }
            return .asking
        }

        enum DriveCard: Equatable { case asking, declined, drove }

        /// Whether a message of the person's is an answer to a card this chat shows, as the iPad's
        /// `SetupChatView` (557-560): it reads once, on the card's folded line, so no bubble repeats
        /// it. One that didn't go through keeps its bubble, which says so.
        func answersCard(_ message: Message) -> Bool {
            guard message.fromPerson, let a = Self.answerMessage(message.text), !a.text.hasPrefix("failed") else { return false }
            return items.contains { if case .card(let shown, _) = $0 { return shown.id == a.id && shown.type == a.type } else { return false } }
        }

        /// Whether an Agree on this card stands under rules the person read here, as tafs cloud judges it at Agree: the card
        /// names a notice (`agrees`), and the **newest** `notice` with that id above the card (Coach reuses ids, and tafs
        /// cloud counts the newest) carries a `rules` list, and its `text` has at least as many non-empty rows (split on
        /// line breaks) as it has rules, and at least one (`rules: []`, a taf with no tools, needs one row). A notice with fewer rows than rules didn't show them all,
        /// so nothing is agreed blind. An older one with words never stands in for a newer one.
        func mayAgree(_ card: Card) -> Bool {
            guard let newest = agreedNotice(card) else { return false }
            // The rows agreed to are KIFF's once tafs cloud serves them: Agree only when KIFF worded every Card, and named them.
            let drawn: Bool
            if newest.servesRows {
                drawn = newest.noticeRows != nil && newest.rowsDigest != nil
            } else {
                // A notice served as before keeps today's check: a row of its text for each rule. Rows split on "\n" as tafs
                // cloud splits them, by the scalar, so a "\r\n" splits too and its "\r" is trimmed with the row's space.
                guard let text = newest.text, let rules = newest.ruleCount else { return false }
                // A row that draws nothing (`HeldCall.showsNothing`) isn't a row, so it never counts toward the rules.
                let rows = text.components(separatedBy: "\n").filter { !HeldCall.showsNothing($0) }
                // A taf with no tools sends `rules: []`: one row that reads is enough, as tafs cloud allows it.
                drawn = rows.count >= max(rules, 1)
            }
            // tafs cloud's own verdict on this confirm (`agreeable`), as the iPhone's and Android's: Agree only where it says
            // yes; a no, a value that isn't a Boolean, or none at all offers none.
            return drawn && card.agreeable == true
        }

        /// The digest of KIFF's rows an Agree on this card agrees to (`rows_digest`), sent with the Agree: nil where the
        /// notice above it isn't served with KIFF's rows, so the Agree goes as before.
        func agreedRowsDigest(_ card: Card) -> String? {
            guard let notice = agreedNotice(card), notice.servesRows, notice.noticeRows != nil else { return nil }
            return notice.rowsDigest
        }

        /// The notice a card's Agree stands under: the newest `notice` named by `agrees` above this showing of the card.
        private func agreedNotice(_ card: Card) -> Card? {
            guard let notice = card.agrees else { return nil }
            // This showing of the card: a card shown again keeps its key, so it's found as itself (its time and answer
            // included), the last such in the chat, never an earlier showing with the same key.
            guard let mine = items.lastIndex(where: { if case .card(let shown, _) = $0 { return shown == card } else { return false } }) else {
                return nil // the card isn't in this chat
            }
            var newest: Card?
            for item in items[..<mine] {
                guard case .card(let shown, _) = item, shown.id == notice, shown.type == "notice" else { continue }
                newest = shown
            }
            return newest
        }

        /// The options to draw on a card: an Agree (value `agree`) only where `mayAgree` holds, whether or not the card
        /// names a notice. So nothing is agreed blind: a card offering Agree with no rules above it keeps its other
        /// options ("Change something") and loses the Agree.
        func drawnOptions(_ card: Card) -> [Card.Option] {
            mayAgree(card) ? card.options : card.options.filter { $0.value != "agree" }
        }

        /// Whether a card's Agree is held back: it offers one (value `agree`) and `mayAgree` doesn't hold. Only then does the
        /// app say the rules didn't come through (`coach.rules_not_shown`), never beside a working Agree or on a confirm
        /// that offers none.
        func holdsBackAgree(_ card: Card) -> Bool {
            card.options.contains { $0.value == "agree" } && !mayAgree(card)
        }

        /// Whether something in this chat waits for the person.
        var waitsForPerson: Bool {
            items.contains { item in
                switch item {
                case .card(let card, _): return card.waitsForPerson
                case .held: return true
                default: return false
                }
            }
        }
    }

    static func time(_ text: String) -> Date? {
        let precise = ISO8601DateFormatter()
        precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return precise.date(from: text) ?? ISO8601DateFormatter().date(from: text)
    }
}

/// The account's Coach, as tafs cloud names it; nil before Coach is started.
struct Coach: Decodable, Equatable {
    let id: String
    let name: String
    /// Coach's KIFF agent (`kiff_agent`): its held calls are held for this subject. Nil from a tafs cloud that doesn't say.
    var kiffAgent: String?
    enum CodingKeys: String, CodingKey { case id, name, kiffAgent = "kiff_agent" }
}

/// A message as it may be sent: 1 to 2,000 characters once trimmed.
enum Outgoing {
    static let longest = 2000

    /// The text to send, or nil when there is nothing to send or it is too long.
    static func text(_ typed: String) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > longest ? nil : trimmed
    }

    /// The text to send with files, as the iPad's `deliverSetupOnce` guard: words or files, never
    /// neither, and never too long. Nil when it can't go.
    static func text(_ typed: String, files: [AttachmentRef]) -> String? {
        guard !files.isEmpty else { return text(typed) }
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > longest ? nil : trimmed
    }

    /// What tafs cloud answers a sent message: the thread gives the same message that id.
    struct Sent: Decodable, Equatable {
        struct Message: Decodable, Equatable { let id: String }
        let session: String
        /// tafs cloud started a new chat for it (the chat named had handed a taf over).
        let newSession: Bool
        let message: Message?
        enum CodingKeys: String, CodingKey { case session, message, newSession = "new_session" }
    }
}

extension CloudClient {
    /// The account's Coach. A plain read: it sends no time zone, so it changes nothing.
    func coach() async throws -> Coach? {
        struct Answer: Decodable { let setup: Coach? }
        let answer: Answer = try await get("/v1/setup")
        return answer.setup
    }

    /// Sends the person's message to a taf's chat: its live one unless `target` names one or
    /// asks for a new one. It starts a run: only ever called for what the person typed and sent.
    /// `answers`: the open question the line answers, sent here alone, never on the stream (`ChatTarget.Answers`).
    func send(_ text: String, to taf: String, target: ChatTarget = .live, files: [AttachmentRef] = [],
              clientMessageID: String? = nil, answers: ChatTarget.Answers? = nil) async throws -> Outgoing.Sent {
        guard let text = Outgoing.text(text, files: files) else { throw CloudRefusal(status: 0, body: Data(#"{"error":"not_a_message"}"#.utf8)) }
        let body = try await post("/v1/tafs/\(Self.escaped(taf))/messages",
                                  body: ChatTarget.Message(text, target, files: files, id: clientMessageID, answers: answers))
        guard let sent = try? JSONDecoder().decode(Outgoing.Sent.self, from: body) else { throw KIFFError.unreadable }
        return sent
    }

    /// Answers a card that waits with one of its own options, as data. The run that waited
    /// goes on. Only a choice is answered this way: never a card whose answer is a signature.
    /// An Agree over KIFF's rows names them (`rowsDigest`, `rows_digest`) and carries this device's fresh signed read of
    /// its planque grants (`proof`, `Planque-Device-Signature`), from which tafs cloud rebuilds the rows (docs/coach.md,
    /// the rows); without it, such an Agree is `rows_none`. No other answer carries either.
    func answer(_ card: Thread.Card, with option: Thread.Card.Option, in taf: String, rowsDigest: String? = nil,
                proof: String? = nil) async throws {
        guard card.isChoice, !card.grants, card.options.contains(option) else {
            throw CloudRefusal(status: 0, body: Data(#"{"error":"not_this_cards_answer"}"#.utf8))
        }
        let agree = option.value == "agree"
        var fields = ["answer": option.value]
        if let session = card.session { fields["session"] = session }
        if agree, let rowsDigest { fields["rows_digest"] = rowsDigest }
        let headers = agree ? proof.map { ["Planque-Device-Signature": $0] } ?? [:] : [:]
        _ = try await post("/v1/tafs/\(Self.escaped(taf))/components/\(Self.escaped(card.id))/answer", body: fields, headers: headers)
    }

    /// Says no to a card whose answer would be a signature: `declined` for an approval, `not now`
    /// for a sign-in. Saying no grants nothing, so it needs no signature. These two words are
    /// the only answers this app ever sends such a card.
    func decline(_ card: Thread.Card, in taf: String) async throws {
        let word: String
        switch card.type {
        case "approval": word = "declined"
        case "sign_in": word = "not now"
        case "app_event": word = "declined"
        default: throw CloudRefusal(status: 0, body: Data(#"{"error":"not_this_cards_answer"}"#.utf8))
        }
        var fields = ["answer": word]
        if let session = card.session { fields["session"] = session }
        _ = try await post("/v1/tafs/\(Self.escaped(taf))/components/\(Self.escaped(card.id))/answer", fields)
    }

    /// Allows AI use, for the version of the words the person read.
    func allowAI(version: String) async throws {
        _ = try await post("/v1/me/ai-consent", ["version": version])
    }

    /// The thread of the person's chats with a taf, or with Coach; with `session`, that chat's alone.
    /// `proof` is this device's signed read of its planque grants (`Planque-Device-Signature`), as the
    /// iPad's `setupThread(_:session:proof:can:)` sends with Coach's thread: with it, tafs cloud reads
    /// the account's grants and marks each waiting approval or sign-in whose sign-in can't be narrowed
    /// to the job (`wider`, kiff/tafs `markSigns`, `markWider`). Without it, the cards come unmarked.
    /// No `?can=`: this Mac signs no step past connect and cards.
    /// `spoken`: with a call's turns (`?spoken_turns=1`), which this app draws (`SpokenTurn`). Only a taf's own chat has
    /// calls: Coach has no Talk, so Coach's thread never asks.
    func thread(of taf: String, session: String? = nil, proof: String? = nil, spoken: Bool = false) async throws -> Thread.Page {
        try await get("/v1/tafs/\(Self.escaped(taf))/conversation" + (session.map { "/\(Self.escaped($0))" } ?? "") + (spoken ? "?spoken_turns=1" : ""),
                      headers: proof.map { ["Planque-Device-Signature": $0] } ?? [:])
    }
}
