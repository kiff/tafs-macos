import Foundation

/// A door's cases (kiff/tafs `docs/doors.md`, "Cases"), as the iPad's `TafsCloud.DoorCase`: one per mail thread, served the
/// same way to every app. The Mac draws what tafs cloud sends and decides nothing itself: the case's status, its messages,
/// the taf's proposal and its reason, and the only buttons it may draw (`actions`), each in tafs cloud's words. Kept only
/// where tafs cloud keeps cases; elsewhere the list is empty and the held replies and knocks work as before.
struct DoorCase: Decodable, Equatable, Identifiable {
    let id: String
    let door: String
    var app: String? = nil
    var label: String? = nil
    let from: String
    var name: String? = nil
    var subject: String? = nil
    /// `waiting_on_you`, `working`, `handled`, `waiting_on_them` or `closed`: tafs cloud's, never worked out here.
    let status: String
    var proposal: Proposal? = nil
    var closed: Closed? = nil
    let at: String
    var messages: [Message] = []
    var actions: [Action] = []
    /// The status in tafs cloud's words and tone (`state`), as an item's state is served: drawn beside the name, never
    /// worded here.
    var state: TafItem.State? = nil
    /// Where the thread came in, in tafs cloud's words ("By email"): `label` is the connected app's ("Gmail"), never the
    /// channel, so the thread draws this line and none of its own.
    var sourceLine: String? = nil
    /// "Since 14 Dec", from when the case opened, in the person's language and zone, as tafs cloud words it.
    var sinceLine: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, door, app, label, from, name, subject, status, proposal, closed, at, messages, actions, state
        case sourceLine = "source_line", sinceLine = "since_line"
    }

    init(id: String, door: String, from: String, status: String, at: String) {
        self.id = id; self.door = door; self.from = from; self.status = status; self.at = at
    }

    /// As tafs cloud serves one case: a key it leaves out is an empty list, never a failed read.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        door = try c.decode(String.self, forKey: .door)
        app = try c.decodeIfPresent(String.self, forKey: .app)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        from = try c.decode(String.self, forKey: .from)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        status = try c.decode(String.self, forKey: .status)
        proposal = try c.decodeIfPresent(Proposal.self, forKey: .proposal)
        closed = try c.decodeIfPresent(Closed.self, forKey: .closed)
        at = try c.decode(String.self, forKey: .at)
        messages = try c.decodeIfPresent([Message].self, forKey: .messages) ?? []
        actions = try c.decodeIfPresent([Action].self, forKey: .actions) ?? []
        // The thread's lines are drawn only as served: one that doesn't read is left out, never a failed case.
        state = try? c.decodeIfPresent(TafItem.State.self, forKey: .state)
        sourceLine = Self.line(try? c.decodeIfPresent(String.self, forKey: .sourceLine))
        sinceLine = Self.line(try? c.decodeIfPresent(String.self, forKey: .sinceLine))
    }

    /// A served line as drawn: one line, no direction or invisible character, nil when nothing is left.
    static func line(_ text: String?) -> String? {
        guard let text else { return nil }
        let shown = fileName(text)
        return blankAlone(shown) ? nil : shown
    }

    /// A line from outside (a file's name, the writer's name, the subject, as the writer's mail gave them) as drawn: the
    /// characters tafs cloud drops from names (its `HIDDEN_IN_NAMES`) dropped here too: direction marks (U+202A–202E,
    /// U+2066–2069, U+200E, U+200F, U+061C), zero-width and invisible ones (U+00AD, U+180E, U+200B–200D, U+2060–2064,
    /// U+FEFF), deprecated format characters (U+206A–206F) and tags (U+E0000–E007F); each control character becomes a
    /// space. So "invoice\u{202E}fdp.exe" can't be drawn as "invoiceexe.pdf".
    static func fileName(_ text: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in Words.withoutDirection(text).unicodeScalars where !hidden(scalar.value) {
            kept.append(scalar.properties.generalCategory == .control || scalar.properties.generalCategory == .lineSeparator
                || scalar.properties.generalCategory == .paragraphSeparator ? " " : scalar)
        }
        return String(kept).trimmingCharacters(in: .whitespaces)
    }

    /// The invisible characters `fileName` drops besides direction marks; the set a held reason made only of them is no
    /// reason for (`HeldCall.showsNothing`, table B's B2g), the iPhone's `TafsCloud.Handling.hidden`.
    static func hidden(_ v: UInt32) -> Bool {
        v == 0x00AD || v == 0x180E || (0x200B...0x200D).contains(v) || (0x2060...0x2064).contains(v) || v == 0xFEFF
            || (0x206A...0x206F).contains(v) || (0xE0000...0xE007F).contains(v)
    }

    /// Table B's B2i: the other characters that draw nothing, as tafs cloud's own check counts them (its `HIDDEN`), the
    /// list in B2i's own words: U+034F, U+0600–U+0605, U+061C, U+06DD, U+070F, U+0890, U+0891, U+08E2, the Hangul fillers
    /// U+115F, U+1160, U+3164 and U+FFA0, U+17B4, U+17B5, U+180B–U+180D, U+180F, the blank braille cell U+2800, the
    /// variation selectors U+FE00–U+FE0F, U+FFF9–U+FFFB, U+110BD, U+110CD, U+13430–U+1343F, U+1BCA0–U+1BCA3 and
    /// U+1D173–U+1D17A. They only decide whether words show: nothing drops them from what's drawn, so an emoji keeps its
    /// variation selector. As the iPhone's `KIFFMapping.drawsNothingAlone`.
    static func drawsNothingAlone(_ v: UInt32) -> Bool {
        switch v {
        case 0x034F, 0x0600...0x0605, 0x061C, 0x06DD, 0x070F, 0x0890, 0x0891, 0x08E2, 0x115F, 0x1160, 0x3164, 0xFFA0,
             0x17B4, 0x17B5, 0x180B...0x180D, 0x180F, 0x2800, 0xFE00...0xFE0F, 0xFFF9...0xFFFB, 0x110BD, 0x110CD,
             0x13430...0x1343F, 0x1BCA0...0x1BCA3, 0x1D173...0x1D17A:
            return true
        default:
            return false
        }
    }

    /// Words already drawn (`hidden` out) that show nothing: empty, or only B2i's characters and spaces.
    static func blankAlone(_ shown: String) -> Bool {
        shown.unicodeScalars.allSatisfy { drawsNothingAlone($0.value) || $0.properties.isWhitespace }
    }

    /// Who wrote, as the screen names them: their name, else how the door has them, each cleaned as a line from outside.
    var who: String { Self.line(name) ?? Self.line(from) ?? "" }
    /// The subject as drawn, cleaned as a line from outside; nil when nothing is left.
    var shownSubject: String? { Self.line(subject) }

    /// Send's signed act: the draft as drawn (its hash only), or the owner's edit of it (the text and its own hash). Nil unless
    /// this Mac's hash of the draft drawn is tafs cloud's (`drawnAsServed`), so nothing is signed for a draft that changed.
    func sendAct(taf: String, edited: String?, hash: (String) -> String) -> KeyAct? {
        guard let draft = proposal?.draft, draft.drawnAsServed(hash) else { return nil }
        if let edited, edited != draft.text {
            return .caseAction(taf: taf, case: id, action: "send", text: edited, textSHA256: hash(edited))
        }
        return .caseAction(taf: taf, case: id, action: "send", text: nil, textSHA256: draft.textSHA256)
    }

    /// The actions this build can take: anything tafs cloud offers later isn't drawn, never guessed at (as Android).
    static let actionsKnown: Set<String> = ["send", "edit", "reply_myself", "close", "archive", "keep", "undo", "pair", "do_it", "connect_app"]

    /// The signed actions this Mac has a signed act for (`KeyAct.caseAction`).
    static let signable: Set<String> = ["send", "reply_myself"]

    /// The buttons this case draws, in tafs cloud's order: only ones this build can take, each with a label; a signed one
    /// only with tafs cloud's prompt words (nothing is signed under the app's own); Edit only beside Send (as Android).
    var drawnActions: [Action] {
        // Blank includes words that draw nothing (`HeldCall.showsNothing`): nothing is signed under a prompt that shows none.
        let blank = { (s: String?) in HeldCall.showsNothing(s ?? "") }
        // A signed action is drawn only where this Mac has its signed act (Send, Reply myself): any other one tafs cloud marks
        // signed would be a button that sends nothing, so it isn't drawn.
        let shown = actions.filter {
            Self.actionsKnown.contains($0.id) && !blank($0.label) && (!$0.isSigned || (!blank($0.prompt) && Self.signable.contains($0.id)))
        }
        return shown.filter { $0.id != "edit" || shown.contains { $0.id == "send" } }
    }

    /// How the case was closed (`close` or `archive`), when, and until when Undo brings it back.
    struct Closed: Decodable, Equatable {
        let at: String
        let how: String
        var undoUntil: String? = nil
        enum CodingKeys: String, CodingKey { case at, how, undoUntil = "undo_until" }
    }

    struct Proposal: Decodable, Equatable {
        /// `draft`, `needs_you` or `archive`.
        let kind: String
        var reason: Reason? = nil
        var draft: Draft? = nil
        /// Why the taf couldn't answer (`no_app`, …), in tafs cloud's word, and what it needs.
        var cantDo: String? = nil
        var needs: [String]? = nil
        /// Why a held draft was held (a link off the door's list, another address, an app named), in tafs cloud's words, read
        /// as a held reply's are: each line cleaned of direction marks; any entry that isn't a line with words is drawn as
        /// the unread line above Send, which stays (`concernsUnread`), as on the held-reply cards and the other apps.
        var concerns: [String] = []
        var concernsUnread = false
        enum CodingKeys: String, CodingKey { case kind, reason, draft, cantDo = "cant_do", needs, concerns }

        private struct Concern: Decodable {
            let line: String?
            init(from decoder: Decoder) throws { line = try? decoder.singleValueContainer().decode(String.self) }
        }

        init(kind: String, reason: Reason? = nil, draft: Draft? = nil) {
            self.kind = kind; self.reason = reason; self.draft = draft
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            kind = try c.decode(String.self, forKey: .kind)
            reason = try c.decodeIfPresent(Reason.self, forKey: .reason)
            draft = try c.decodeIfPresent(Draft.self, forKey: .draft)
            cantDo = try c.decodeIfPresent(String.self, forKey: .cantDo)
            needs = try c.decodeIfPresent([String].self, forKey: .needs)
            if c.contains(.concerns), (try? c.decodeNil(forKey: .concerns)) != true {
                if let entries = try? c.decode([Concern].self, forKey: .concerns) {
                    let cleaned = entries.map { $0.line.map(CallNames.visible) }
                    concerns = cleaned.compactMap { $0 }.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    concernsUnread = cleaned.contains { ($0?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty }
                } else {
                    concernsUnread = true
                }
            }
        }
    }

    /// The taf's one line for the owner, labelled as the taf's. It decides nothing, and is drawn as given.
    struct Reason: Decodable, Equatable {
        var by: String? = nil
        let label: String
        let text: String
        /// When the taf wrote it, and its line, wide and narrow, saying it went to nobody ("Note from Support · not sent to
        /// Lucie Martin"), in tafs cloud's words; without them the label is drawn, as before.
        var at: String? = nil
        var line: String? = nil
        var shortLine: String? = nil
        enum CodingKeys: String, CodingKey { case by, label, text, at, line, shortLine = "short_line" }
        /// Drawn only as the taf's, with a label and a text that aren't blank, as every app draws it.
        var shown: Bool {
            by == "taf" && !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    /// The taf's held reply: to the thread's sender only, with tafs cloud's hash of its exact text.
    struct Draft: Decodable, Equatable {
        let to: String
        var name: String? = nil
        let subject: String
        let text: String
        let textSHA256: String
        /// When the taf drafted it, and its line, wide and narrow ("To Lucie Martin · by email · not sent yet"), in tafs
        /// cloud's words.
        var at: String? = nil
        var line: String? = nil
        var shortLine: String? = nil
        enum CodingKeys: String, CodingKey { case to, name, subject, text, textSHA256 = "text_sha256", at, line, shortLine = "short_line" }
        /// The text drawn here is the text tafs cloud holds: `hash` of it (this Mac's SHA-256, hex, of its UTF-8) equals
        /// `text_sha256`. Only then is Send of the draft as drawn offered and signed, as the other apps.
        func drawnAsServed(_ hash: (String) -> String) -> Bool { hash(text) == textSHA256 }
    }

    /// One message on the thread. A message in has its own id; a reply sent has none, so the screen keys them by place.
    struct Message: Decodable, Equatable {
        var id: String? = nil
        /// `in` (the writer's) or `out` (a reply sent).
        let dir: String
        let from: String
        var name: String? = nil
        var to: String? = nil
        var subject: String? = nil
        var text: String? = nil
        var attachments: Int? = nil
        /// The attachments by name only, as tafs cloud keeps them; none means only the count is drawn.
        var attachmentNames: [String]? = nil
        var proof: String? = nil
        /// A reply's sender: `taf` (sent on its own) or `owner`.
        var by: String? = nil
        /// A reply's sender in tafs cloud's words ("Sent by Support", "Sent by a person"); never "you", which a manager
        /// opening the case isn't.
        var byLine: String? = nil
        let at: String
        var run: String? = nil
        enum CodingKeys: String, CodingKey {
            case id, dir, from, name, to, subject, text, attachments, attachmentNames = "attachment_names", proof, by, byLine = "by_line", at, run
        }
        /// Who wrote it as drawn: the writer's name, else how the door has them, cleaned as a line from outside.
        var writer: String { DoorCase.line(name) ?? DoorCase.line(from) ?? "" }
        /// The attachments' names as drawn (`DoorCase.fileName`): a name left blank by the cleaning isn't drawn.
        var shownAttachmentNames: [String] { (attachmentNames ?? []).map(DoorCase.fileName).filter { !$0.isEmpty } }
    }

    /// One button: what's sent, its words, and for the signed ones the words the security key's sheet shows.
    struct Action: Decodable, Equatable, Identifiable {
        let id: String
        let label: String
        var signed: Bool? = nil
        var prompt: String? = nil
        enum CodingKeys: String, CodingKey { case id, label, signed, prompt }
        /// Signed when tafs cloud marks it, and always for Send and Reply myself, so a send never goes unsigned.
        var isSigned: Bool { signed == true || id == "send" || id == "reply_myself" }
    }
}

/// One row of the list, as tafs cloud serves it: the case's head, with its proposal's kind only and its messages counted.
/// Its thread is read by `doorCase`.
struct DoorCaseRow: Decodable, Equatable, Identifiable {
    let id: String
    let door: String
    var app: String? = nil
    var label: String? = nil
    let from: String
    var name: String? = nil
    var subject: String? = nil
    let status: String
    /// The proposal's kind: `draft`, `needs_you` or `archive`.
    var proposal: String? = nil
    var closed: DoorCase.Closed? = nil
    let at: String
    /// How many messages the thread has.
    var messages: Int = 0
    var actions: [DoorCase.Action] = []
    /// tafs cloud's sentences for what the row can no longer show, drawn as given, never worded here: the stranger's knock
    /// nobody answered is gone (`knock_gone`, Close the one action left), the oldest messages aren't kept (`messages_cut`),
    /// or a reply went out but wasn't saved to the case (`unrecorded`).
    var knockGoneLine: String? = nil
    var messagesCutLine: String? = nil
    var unrecordedLine: String? = nil

    enum CodingKeys: String, CodingKey {
        case id, door, app, label, from, name, subject, status, proposal, closed, at, messages, actions
        case knockGoneLine = "knock_gone_line", messagesCutLine = "messages_cut_line", unrecordedLine = "unrecorded_line"
    }

    /// The sentences tafs cloud sent for this row, in its order: knock gone, messages cut, reply unrecorded.
    var notes: [String] { [knockGoneLine, messagesCutLine, unrecordedLine].compactMap { $0 }.filter { !$0.isEmpty } }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        door = try c.decode(String.self, forKey: .door)
        app = try c.decodeIfPresent(String.self, forKey: .app)
        label = try c.decodeIfPresent(String.self, forKey: .label)
        from = try c.decode(String.self, forKey: .from)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        status = try c.decode(String.self, forKey: .status)
        proposal = try c.decodeIfPresent(String.self, forKey: .proposal)
        closed = try c.decodeIfPresent(DoorCase.Closed.self, forKey: .closed)
        at = try c.decode(String.self, forKey: .at)
        messages = try c.decodeIfPresent(Int.self, forKey: .messages) ?? 0
        actions = try c.decodeIfPresent([DoorCase.Action].self, forKey: .actions) ?? []
        knockGoneLine = try c.decodeIfPresent(String.self, forKey: .knockGoneLine)
        messagesCutLine = try c.decodeIfPresent(String.self, forKey: .messagesCutLine)
        unrecordedLine = try c.decodeIfPresent(String.self, forKey: .unrecordedLine)
    }

    var who: String { DoorCase.line(name) ?? DoorCase.line(from) ?? "" }
    /// The subject as drawn, cleaned as a line from outside.
    var shownSubject: String? { DoorCase.line(subject) }
}

/// The list, read whole: a row that doesn't read fails the read, so the screen keeps its last list and says it wasn't read,
/// never drops a case waiting on the owner without a sign.
struct DoorCaseList: Decodable, Equatable {
    var cases: [DoorCaseRow] = []
    enum CodingKeys: String, CodingKey { case cases }
    init(from decoder: Decoder) throws {
        cases = try decoder.container(keyedBy: CodingKeys.self).decodeIfPresent([DoorCaseRow].self, forKey: .cases) ?? []
    }
}

/// A signed action (Send, Reply myself) asked of the unsigned path: refused here, before anything is sent.
struct CaseActionUnsigned: Error, Equatable {}

extension CloudClient {
    func casesPath(_ taf: String) -> String { "/v1/tafs/\(Self.escaped(taf))/cases" }

    /// The taf's cases, waiting on the owner first, as tafs cloud orders them.
    func cases(_ taf: String) async throws -> [DoorCaseRow] {
        let list: DoorCaseList = try await get(casesPath(taf), saying: true)
        return list.cases
    }

    /// One case, served bare, with its messages and the taf's proposal.
    func doorCase(_ taf: String, case id: String) async throws -> DoorCase {
        try await get(casesPath(taf) + "/\(Self.escaped(id))", saying: true)
    }

    /// One of the case's unsigned actions (Close, Archive, Keep, Undo, Pair, Do it with what to do). A signed one goes
    /// through `KeyAct.caseAction` and `signedDoorChange`, never here. An action the case doesn't offer now is 409.
    func caseAction(_ taf: String, case id: String, action: String, say: String? = nil) async throws {
        // A send never goes unsigned: Send and Reply myself only through `KeyAct.caseAction` and the key.
        guard !DoorCase.Action(id: action, label: "").isSigned else { throw CaseActionUnsigned() }
        var body = ["action": action]
        if let say { body["say"] = say }
        _ = try await doorChange("POST", casesPath(taf) + "/\(Self.escaped(id))/actions", body: body)
    }
}
