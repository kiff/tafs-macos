import CryptoKit
import Foundation

/// One taf's doors, for its Setup and its Activity, read from tafs cloud with the person's
/// session, as the iPad's `DoorsModel`.
@MainActor
final class DoorsModel: ObservableObject {
    @Published private(set) var doors: [TafDoors.Door] = []
    @Published private(set) var apps: [TafDoors.App] = []
    @Published private(set) var knocks: [TafDoors.Knock] = []
    /// The replies waiting for the owner to send them, each with the exact text that would go.
    @Published private(set) var replies: [TafDoors.HeldReply] = []
    /// The writers the taf couldn't help, for the owner to answer in their own words or ignore.
    @Published private(set) var unanswered: [TafDoors.Unanswered] = []
    @Published private(set) var loaded = false
    @Published private(set) var busy = false
    @Published var error: String?
    /// The door's mail threads, as tafs cloud lists them (waiting on the owner first). A read that fails keeps the last list
    /// and says so (`casesError`): what a case covers shows nowhere else, so it never vanishes without a sign.
    @Published private(set) var cases: [DoorCaseRow] = []
    @Published private(set) var casesError: String?
    /// The thread open on Activity, read whole when its row is clicked.
    @Published private(set) var openCase: DoorCase?

    private let cloud: CloudClient
    /// tafs cloud's id for the taf.
    private let taf: String

    /// Stops a Slack door's planque subscription (grant, trigger), signed by this Mac's device key; nil without one.
    var unsubscribe: ((String, String) async throws -> Void)?

    init(cloud: CloudClient, taf: String) {
        self.cloud = cloud
        self.taf = taf
    }

    /// The open knocks to draw: one on a drawn case is on that case's thread instead (the chat, the door and Activity alike).
    var openKnocks: [TafDoors.Knock] { knocks.filter { $0.state == "open" && !isCovered($0.caseID) } }
    /// The held replies and the writers it couldn't answer to draw: one on a drawn case is on that case's thread instead.
    var shownReplies: [TafDoors.HeldReply] { replies.filter { !isCovered($0.caseID) } }
    var shownUnanswered: [TafDoors.Unanswered] { unanswered.filter { !isCovered($0.caseID) } }

    /// The apps that can still be turned on: one door of each per taf.
    var addable: [TafDoors.App] {
        apps.filter { app in !doors.contains { $0.kind == app.kind } }
    }

    /// Waits between tries of a read that failed: a first request after waking often times out.
    var retryDelays: [UInt64] = [1_000_000_000, 3_000_000_000]

    /// How many door changes this Mac has sent (a door added, changed or removed, a key made or revoked, a reply sent or
    /// dropped, a knock answered), as Android's `doorChanges`: a read begun before one is older than the change's own
    /// answer, so it's dropped rather than drawn over that answer, or over the refusal it says.
    private var changes = 0

    /// A change starts: any read already on its way is now older than what the change will say.
    private func changing() { changes += 1 }

    /// A change's request to tafs cloud, counted again when it ends, answered or refused: a read begun while it was on
    /// its way may have been read before it landed, so it's dropped too. A read begun after this is drawn.
    private func sending<T>(_ request: () async throws -> T) async rethrows -> T {
        defer { changes += 1 }
        return try await request()
    }

    /// Reads the doors, trying again quietly when a read fails; only a read that keeps
    /// failing says so, in plain words. A read a change from this Mac overtook is dropped, its failure too (`changes`).
    func load() async {
        let begun = changes
        for attempt in 0...retryDelays.count {
            do {
                let page = try await cloud.doors(of: taf)
                // A change sent since this read began: its answer is newer than this read. Drop the read; nothing is wiped.
                guard changes == begun else { return }
                doors = page.doors
                apps = page.apps
                knocks = page.knocks
                replies = page.replies
                unanswered = page.unanswered
                loaded = true
                error = nil
                return
            } catch is CancellationError {
                // The screen went away before the read ended: nothing went wrong.
                return
            } catch let error as URLError where error.code == .cancelled {
                return
            } catch {
                guard attempt < retryDelays.count else { break }
                // Read before the await: Swift 5.7 refuses an actor's property passed into an async call
                // ("cannot be passed 'inout' to 'async' function call").
                let delay = retryDelays[attempt]
                do { try await Task.sleep(nanoseconds: delay) } catch { return }
            }
        }
        guard changes == begun else { return }
        error = Words.app("door.not_read")
    }

    /// Turns a door on that needs nothing more (email). WhatsApp's goes through `addWhatsApp`.
    func add(_ app: TafDoors.App) async -> TafDoors.Door? {
        let cloud = cloud, taf = taf
        return await work { try await cloud.addDoor(taf, app: app.id) }
    }

    /// Where WhatsApp's signup page opens: the system's private sign-in sheet, for tafs cloud's own host only, which
    /// catches `tafs:` itself. A test stands in for it.
    lazy var signupSheet: KIFFSheet = SystemKIFFSheet(host: URL(string: CloudClient.base)?.host ?? "cloud.tafs.kiff.dev")
    /// The time now, for the signup's 15 minutes; a test sets it.
    var now: () -> Date = { Date() }

    /// Adds a WhatsApp door, as the iPad's `DoorsModel.add` for WhatsApp: tafs cloud's signup page in the sign-in sheet,
    /// with this signup's own `state` (`WhatsAppSignup`). Only its own return is taken (this state, this taf, within
    /// 15 minutes); then the door is made with Meta's code, as the session. A closed sheet says nothing; a return that
    /// isn't this signup's, or comes without a code, says the signup didn't finish.
    func addWhatsApp(_ app: TafDoors.App) async -> TafDoors.Door? {
        let signup = WhatsAppSignup(taf: taf, opened: now())
        guard let page = signup.page() else { return nil }
        error = nil
        let back: URL
        do {
            back = try await signupSheet.open(page, callbackScheme: WhatsAppSignup.scheme)
        } catch AppSignIn.Failure.closed {
            return nil
        } catch {
            self.error = Words.app("door.whatsapp_signup_did_not_finish")
            return nil
        }
        guard let answer = signup.answer(back, now: now()) else {
            error = Words.app("door.whatsapp_signup_did_not_finish")
            return nil
        }
        let cloud = cloud, taf = taf
        return await work { try await cloud.addDoor(taf, app: app.id, extra: WhatsAppSignup.doorFields(answer)) }
    }

    func setOpen(_ door: TafDoors.Door, _ open: Bool) async {
        let cloud = cloud, taf = taf
        _ = await work { try await cloud.setDoorOpen(taf, door: door.id, open: open) }
    }

    /// An API door's acts on this Mac's security key, through its PIN sheet, set by the window; nil where this Mac has no
    /// key, and each says to approve on another device.
    var signWithKey: ((KeyAct, String) async throws -> String)?

    /// An email door's answer setting (design/door-switches-apple-mockup, frames 5 and 6), as the iPhone's `setAnswers`:
    /// turning on is signed on this Mac's key in tafs cloud's `on_prompt` words, turning off is a click with the session.
    /// A Mac without a key says to approve on another device and sends nothing. A refusal, a closed sheet or no key leaves
    /// the switch as tafs cloud last answered: it never shows on while nothing was sent.
    func setAnswers(_ door: TafDoors.Door, replies: Bool, on: Bool, prompt: String) async {
        // A click while the key's sheet is up starts nothing: the switches are disabled while busy, and this holds it.
        guard door.hasAnswerSettings, !busy else { return }
        if on {
            let body = replies ? TafDoors.Door.answersBody(replies: "auto") : TafDoors.Door.answersBody(provenSenders: true)
            _ = await signed(.doorAnswers(taf: taf, door: door.id, body: body), named: prompt)
        } else {
            let cloud = cloud, taf = taf
            _ = await work { try await cloud.turnOffAnswers(taf, door: door.id, replies: replies) }
        }
    }

    /// Opens a paused API door again, on the key, as the iPad's `reopen`: it re-admits a caller the owner may have paused
    /// for misuse. Pausing is `setOpen(false)`, never signed.
    func reopenAPI(_ door: TafDoors.Door) async {
        _ = await signed(.reopenAPIDoor(taf: taf, door: door.id), named: door.label)
    }

    /// Revokes one of an API door's keys, on the key, as the iPad's `revoke`: its next request is refused.
    func revokeAPIKey(_ door: TafDoors.Door, _ key: TafDoors.Door.Key) async {
        guard let changed = await signed(.revokeAPIDoorKey(taf: taf, door: door.id, key: key.id), named: key.shownName) else { return }
        if changed == nil, let i = doors.firstIndex(where: { $0.id == door.id }) { doors[i].keys.removeAll { $0.id == key.id } }
    }

    /// One API door act on the key: the act's request, with the key's assertion over it. Nil when it didn't go (a closed
    /// sheet says nothing; anything else says why), else the door tafs cloud answered, when it answered one.
    private func signed(_ act: KeyAct, named: String) async -> TafDoors.Door?? {
        guard let sign = signWithKey else {
            error = Words.app("approval.device_can_not_approve_approve")
            return nil
        }
        let cloud = cloud
        changing()
        busy = true
        defer { busy = false }
        do {
            let assertion = try await sign(act, act.title(Words.app, device: named))
            let door = try await sending { try await cloud.signedDoorChange(act, assertion: assertion) }
            if let door, let i = doors.firstIndex(where: { $0.id == door.id }) { doors[i] = door }
            error = nil
            return .some(door)
        } catch is CancellationError {
            return nil
        } catch {
            self.error = NeedsYouModel.why(error)
            return nil
        }
    }

    /// The key just made, held only until its sheet closes (`keyShown`): never kept, never shown again.
    @Published private(set) var issued: CloudClient.IssuedKey?

    /// An API door's new key, on the security key, as the iPad's `newKey`: its name (the door's own when left blank),
    /// then the key once, in its own sheet. Without a key on this Mac it says to approve elsewhere.
    func newKey(_ door: TafDoors.Door, name: String) async -> Bool {
        guard let sign = signWithKey else {
            error = Words.app("approval.device_can_not_approve_approve")
            return false
        }
        let act = KeyAct.newAPIDoorKey(taf: taf, door: door.id, name: APIInstructions.keyName(name, door: door.label))
        let cloud = cloud
        changing()
        busy = true
        defer { busy = false }
        do {
            let assertion = try await sign(act, act.title(Words.app, device: door.label))
            issued = try await sending { try await cloud.newDoorKey(act, assertion: assertion) }
            error = nil
            await load()
            return true
        } catch is CancellationError {
            return false
        } catch {
            self.error = NeedsYouModel.why(error)
            return false
        }
    }

    /// The key's sheet was left: the key is forgotten here, and the list only ever has its last four.
    func keyShown() { issued = nil }

    func remove(_ door: TafDoors.Door) async {
        // An API door is removed on the key, as the iPad's `removeAPI`: its keys stop working with it.
        if door.kind == "api" {
            if await signed(.removeAPIDoor(taf: taf, door: door.id), named: door.label) != nil { doors.removeAll { $0.id == door.id } }
            return
        }
        // A Slack door with a channel subscription: planque's subscription is stopped first, as the iPad's
        // `removeSlackDoor`, on planque's safe route signed by this Mac's device key (`unsubscribe`). Without that, or if
        // planque refuses, the door stays and says why: a door left without its subscription would still be delivered to.
        if door.kind == "slack", let grant = door.grant, let trigger = door.trigger {
            guard let unsubscribe else {
                error = Words.app("door.start_connected_tools_first_slack", ["device": Words.app("device.mac")])
                return
            }
            do {
                try await unsubscribe(grant, trigger)
            } catch {
                self.error = Words.app("door.slack_subscription_not_stopped_door", ["why": NeedsYouModel.why(error)])
                return
            }
        }
        let cloud = cloud, taf = taf
        _ = await work { () -> TafDoors.Door? in
            try await cloud.removeDoor(taf, door: door.id)
            self.doors.removeAll { $0.id == door.id }
            return nil
        }
    }

    /// One page of the taf's Activity record (`activity/sections/{kind}`): nil where tafs cloud serves no sections yet.
    func section(_ kind: String, cursor: String?) async throws -> ActivitySection? {
        try await cloud.activitySection(taf, kind: kind, cursor: cursor)
    }

    func pair(_ door: TafDoors.Door, sender: String, name: String) async {
        let sender = sender.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sender.isEmpty else { return }
        let cloud = cloud, taf = taf
        _ = await work { try await cloud.pair(taf, door: door.id, sender: sender, name: name) }
    }

    func unpair(_ door: TafDoors.Door, _ key: TafDoors.Door.Key) async {
        let cloud = cloud, taf = taf
        _ = await work { try await cloud.unpair(taf, door: door.id, sender: key.id) }
    }

    /// The hex SHA-256 of a held reply's text as drawn here, UTF-8: what Send names.
    nonisolated static func textSHA256(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Send: on the security key, behind tafs cloud's own prompt, it names the SHA-256 of the text drawn here, so only
    /// that text goes. When that isn't the hash tafs cloud gave, or tafs cloud says the reply changed, nothing is asked
    /// or sent: the reply is read again, and tafs cloud's words say why.
    func send(_ reply: TafDoors.HeldReply) async {
        let hash = Self.textSHA256(reply.text)
        guard hash == reply.textSHA256 else {
            // Read again first: a read that works clears the error, and these words must stay.
            await load()
            error = reply.words.changed
            return
        }
        guard let sign = signWithKey else {
            error = Words.app("approval.device_can_not_approve_approve")
            return
        }
        let act = KeyAct.sendHeldReply(taf: taf, run: reply.run, textSHA256: hash)
        let cloud = cloud
        changing()
        busy = true
        defer { busy = false }
        do {
            let assertion = try await sign(act, act.title(Words.app, device: reply.words.prompt))
            _ = try await sending { try await cloud.signedDoorChange(act, assertion: assertion) }
            replies.removeAll { $0.run == reply.run }
            error = nil
        } catch is CancellationError {
            return
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            await load()
            error = refusal.words ?? reply.words.changed
        } catch {
            self.error = NeedsYouModel.why(error)
        }
    }

    // MARK: - Mail threads (docs/doors.md, "Cases")

    /// Reads the threads, on Activity after the doors: none where tafs cloud keeps none (404 reads as no cases, as
    /// Android); a failed read keeps the last. A read a change from this Mac overtook is dropped, as the doors' read is.
    /// Whether an item (a knock, a held reply, a writer the taf couldn't answer) is on a case drawn from the cases list: it's
    /// drawn on that case's thread only, never twice, on every screen. The lists stay whole and are filtered when drawn, so an
    /// item whose case leaves the list shows again at once.
    func isCovered(_ caseID: String?) -> Bool {
        guard let caseID else { return false }
        return cases.contains { $0.id == caseID }
    }

    /// The doors, then the cases with them, so every screen leaves the same covered items out from the first draw.
    func loadWithCases() async {
        await load()
        await loadCases()
    }

    func loadCases() async {
        let begun = changes
        do {
            let rows = try await cloud.cases(taf)
            guard changes == begun else { return }
            cases = rows
            casesError = nil
        } catch let refusal as CloudRefusal where refusal.status == 404 {
            guard changes == begun else { return }
            cases = []
            casesError = nil
        } catch is CancellationError {
            return
        } catch {
            guard changes == begun else { return }
            casesError = Words.app("door.not_read")
        }
    }

    /// Opens a thread: read whole, its messages and the taf's proposal, with the buttons tafs cloud offers now.
    func open(case id: String) async {
        do {
            openCase = try await cloud.doorCase(taf, case: id)
            error = nil
        } catch is CancellationError {
        } catch {
            self.error = NeedsYouModel.why(error)
        }
    }

    /// Back to the list.
    func closeCase() { openCase = nil }

    /// Takes one of the case's actions, as tafs cloud offers it. Send and Reply myself go on the security key behind tafs
    /// cloud's prompt over the exact body (`KeyAct.caseAction`); Send of the draft only when this Mac's hash of the text drawn
    /// is tafs cloud's, else the case is read again and nothing is signed. The rest are plain POSTs. A refusal (409, not
    /// offered now) reads the case again. True when it was taken.
    @discardableResult
    func act(_ view: DoorCase, _ action: DoorCase.Action, text: String?) async -> Bool {
        let cloud = cloud
        var signedAct: KeyAct?
        switch action.id {
        case "send":
            // An edit cleared to nothing sends nothing.
            if let text, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
            guard let act = view.sendAct(taf: taf, edited: text, hash: Self.textSHA256) else { await open(case: view.id); return false }
            signedAct = act
        case "reply_myself":
            guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            signedAct = .caseAction(taf: taf, case: view.id, action: "reply_myself", text: text, textSHA256: Self.textSHA256(text))
        default:
            // A signed action this build has no signed act for: refused here, never sent on the plain path.
            if action.isSigned {
                error = Words.app("chat.not_sent_short")
                return false
            }
        }
        var assertion: String?
        if let act = signedAct {
            guard let sign = signWithKey, let prompt = action.prompt else {
                error = Words.app("approval.device_can_not_approve_approve")
                return false
            }
            do { assertion = try await sign(act, act.title(Words.app, device: prompt)) } catch { return false }
        }
        changing()
        busy = true
        defer { busy = false }
        do {
            if let act = signedAct, let assertion {
                _ = try await sending { try await cloud.signedDoorChange(act, assertion: assertion) }
            } else {
                try await sending { try await cloud.caseAction(taf, case: view.id, action: action.id, say: action.id == "do_it" ? text : nil) }
            }
            error = nil
            await open(case: view.id)
            await loadCases()
            return true
        } catch {
            // Read again first, then say why: the re-read clears the error, so the refusal's words are set after it.
            let why = (error as? CloudRefusal)?.words ?? NeedsYouModel.why(error)
            await open(case: view.id)
            self.error = why
            return false
        }
    }

    /// Don't send: nothing goes, so nothing is signed; the reply leaves Needs you.
    func discard(_ reply: TafDoors.HeldReply) async {
        changing()
        busy = true
        defer { busy = false }
        do {
            try await sending { try await cloud.discardHeldReply(taf, run: reply.run) }
            replies.removeAll { $0.run == reply.run }
            error = nil
        } catch {
            self.error = NeedsYouModel.why(error)
        }
    }

    /// Answer them yourself: the owner's words, exactly as typed, on the security key behind tafs cloud's own prompt. The
    /// key signs the text's SHA-256 with it, so only that text goes. True once it's sent, so the box can empty.
    @discardableResult
    func sendOwn(_ item: TafDoors.Unanswered, text: String) async -> Bool {
        guard TafDoors.Unanswered.sendable(text) else { return false }
        guard let sign = signWithKey else {
            error = Words.app("approval.device_can_not_approve_approve")
            return false
        }
        let act = KeyAct.sendOwnReply(taf: taf, run: item.run, text: text, textSHA256: Self.textSHA256(text))
        let cloud = cloud
        changing()
        busy = true
        defer { busy = false }
        do {
            let assertion = try await sign(act, act.title(Words.app, device: item.words.prompt))
            _ = try await sending { try await cloud.signedDoorChange(act, assertion: assertion) }
            unanswered.removeAll { $0.run == item.run }
            error = nil
            return true
        } catch is CancellationError {
            return false
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            await load()
            error = refusal.words ?? item.words.changed
            return false
        } catch {
            self.error = NeedsYouModel.why(error)
            return false
        }
    }

    /// Ignore: nothing goes to the writer, so nothing is signed; it leaves the list.
    func ignore(_ item: TafDoors.Unanswered) async {
        changing()
        busy = true
        defer { busy = false }
        do {
            try await sending { try await cloud.discardHeldReply(taf, run: item.run) }
            unanswered.removeAll { $0.run == item.run }
            error = nil
        } catch {
            self.error = NeedsYouModel.why(error)
        }
    }

    /// The owner's answer to a knock. "do" starts the taf's run from their words.
    func answer(_ knock: TafDoors.Knock, _ action: String, say: String? = nil) async {
        changing()
        busy = true
        defer { busy = false }
        do {
            try await sending { try await cloud.answerKnock(taf, knock: knock.id, action: action, say: say) }
            // Pairing keeps the message waiting, with Do it and Ignore.
            if action == "pair" { await load() } else { knocks.removeAll { $0.id == knock.id } }
            error = nil
        } catch let refusal as CloudRefusal where refusal.status == 429 && refusal.words == nil {
            // In the app's words, as the chat says it, not tafs cloud's.
            self.error = Words.app("door.knock.too_many")
        } catch {
            self.error = NeedsYouModel.why(error)
        }
    }

    /// A change on tafs cloud that answers with the door: it replaces the one shown.
    private func work(_ change: @escaping () async throws -> TafDoors.Door?) async -> TafDoors.Door? {
        changing()
        busy = true
        defer { busy = false }
        do {
            guard let door = try await sending(change) else { return nil }
            if let i = doors.firstIndex(where: { $0.id == door.id }) { doors[i] = door } else { doors.append(door) }
            return door
        } catch {
            self.error = NeedsYouModel.why(error)
            return nil
        }
    }
}

/// Each taf's doors, one model per taf, made the first time it's asked for: none for a taf
/// tafs cloud doesn't run, as the iPad's `AppModel.doors(for:)`.
@MainActor
final class DoorModels: ObservableObject {
    private var models: [String: DoorsModel] = [:]
    /// The security key's approval, handed to each taf's doors for an API door's acts; nil without a key.
    var signWithKey: ((KeyAct, String) async throws -> String)? {
        didSet { for model in models.values { model.signWithKey = signWithKey } }
    }
    /// planque's safe route that stops a Slack door's subscription, signed by the device key; nil without one.
    var unsubscribe: ((String, String) async throws -> Void)? {
        didSet { for model in models.values { model.unsubscribe = unsubscribe } }
    }

    func model(for taf: Home.Taf, cloud: CloudClient) -> DoorsModel? {
        if let model = models[taf.id] { return model }
        guard let id = taf.tafID else { return nil }
        let model = DoorsModel(cloud: cloud, taf: id)
        model.signWithKey = signWithKey
        model.unsubscribe = unsubscribe
        models[taf.id] = model
        return model
    }
}
