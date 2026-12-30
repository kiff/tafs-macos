import LocalAuthentication
import SwiftUI

/// The calls waiting for the person, and their answers, for the Needs you screen.
@MainActor
final class NeedsYouModel: ObservableObject {
    enum State: Equatable {
        case loading
        case loaded([HeldCall])
        /// The list couldn't be read: KIFF's code, or the network's own words.
        case unread(why: String)
    }

    @Published private(set) var state: State = .loading
    /// Why the last answer wasn't taken, by the call it was for.
    @Published private(set) var notTaken: [String: String] = [:]
    /// The call being answered now: its buttons wait.
    @Published private(set) var answering: String?
    /// "Did this happen?": the money calls whose outcome KIFF can't prove, newest first.
    @Published private(set) var unproven: [Unproven] = []
    /// The steps the tafs handed their owner, as Home last listed them, less those answered here.
    @Published private(set) var steps: [YourStep] = []
    /// The steps being answered now: their buttons wait.
    @Published private(set) var answeringSteps: Set<String> = []
    /// Why the last step wasn't answered, in the iPad's words.
    @Published private(set) var stepNotAnswered: String?
    /// Why the run a held call paused didn't go on after its answer (`HeldContinue`): tafs cloud's words when the run had
    /// already ended, or what didn't go through and why. Nil once it went on.
    @Published private(set) var runNotContinued: String?
    /// The taf at tafs cloud that acts as a KIFF agent (Home's `tafID`), set by the window: a held call's run is continued
    /// by it. Nil for an agent tafs doesn't run, whose call has no run to continue.
    var tafOf: @MainActor (String) -> String? = { _ in nil }
    /// The name of the person's taf that acts as a KIFF agent, from the same list the card's heading reads, set by the
    /// window. A held call whose taf has no name here takes no yes of any kind, only Refuse, until the name is read: a
    /// yes under "A taf" says yes to nobody the person can tell. Nil until it's set, so an unwired screen asks nothing.
    var nameOf: @MainActor (String) -> String? = { _ in nil }

    /// The account's Coach's KIFF agent (`kiff_agent` of tafs cloud's Setup), set by the window once it's read: Home lists
    /// no Coach among the tafs, so a call held for Coach itself is named Coach by this, as the iPad's `isCoach`.
    var coachAgent: String?

    /// Whether the list the names come from has been read (`nameOf`'s): a list still being read names nobody yet, and
    /// isn't a taf with no name. Set by the window; true for a screen with no list to read.
    var namesRead: @MainActor () -> Bool = { true }

    /// Whether `agent` is Coach's own: the one named `setup`, or this account's Coach (`coachAgent`).
    func isCoach(_ agent: String) -> Bool {
        agent == CoachStart.agentID || (coachAgent.map { !$0.isEmpty && $0 == agent } ?? false)
    }

    /// Whether `call`'s taf is named here (`nameOf`), or it's Coach's own: every yes waits for it.
    func named(_ call: HeldCall) -> Bool { isCoach(call.subject) || (nameOf(call.subject).map { !$0.isEmpty } ?? false) }

    /// Whether `call`'s taf is known to have no name here: the list was read and doesn't name it. Only then does the
    /// card say that it can only be refused; while the list is read, it offers no yes and says nothing of it.
    func unnamed(_ call: HeldCall) -> Bool { !named(call) && namesRead() }
    /// The chat that asked, once an approval on Needs you went through (design/approve-back-to-chat-mockup): the window
    /// opens it, then sets it back to none (`NeedsYouView.backToChat`). Never for a refusal, a failure or no chat named.
    @Published var backTo: HeldContinue.AskingChat?
    /// Steps answered or ended here that Home may still list.
    private var answeredSteps: Set<String> = []
    /// The answers on their way: cancelled at sign-out, so none outlives its session.
    private var stepAnswers: [String: Task<Void, Never>] = [:]
    /// Of tafs cloud's count, the steps answered here that it still counts, as the iPad's.
    private var answeredStillCounted = 0
    /// Coach's chats waiting on the person, as Home last listed them (`coach_waiting`), and its
    /// "Set all aside" (`coach_waiting_clear`).
    @Published private(set) var coachWaitingListed: [CoachWaiting] = []
    /// Coach's chats that waited more than a day, as Home last said them: one line, counted nowhere.
    @Published private(set) var coachWaitingOlder: CoachWaitingOlder?
    /// The taf questions waiting on the person (`replies_waiting`), as Home lists them: each opens its taf's chat.
    @Published private(set) var repliesWaiting: [ReplyWaiting] = []
    /// The saved sign-ins that need the owner, as Home lists them (`sign_ins`), less those put off here just now.
    @Published private(set) var signIns: [SignInNeed] = []
    /// Apps whose sign-in ended, for a taf this person manages, as Home lists them (`reconnects`).
    @Published private(set) var reconnects: [Reconnect] = []
    /// Asks planque for a cloud connection's live sign-in view, signed by this Mac's device key; nil where it can't.
    var siteSignIn: ((String) async throws -> SiteSignInView)?
    /// Steps a taf handed its person in the hosted browser, then sends it held for them, as Home lists them (`your_turns`,
    /// `held_sends`), less one answered here while tafs cloud catches up.
    @Published private(set) var yourTurns: [YourTurn] = []
    /// Home's one order of what waits (`needs_you_order`); nil while Home leaves it out, and the page keeps its own order.
    @Published private(set) var order: [NeedsYouRef]?
    /// The hand of the Your turn being opened or put off: one at a time.
    @Published private(set) var answeringTurn: String?
    /// planque's live view for a Your turn, and its Not now, each signed as Sign in again is; nil where this Mac can't.
    var handView: ((YourTurn) async throws -> SiteSignInView)?
    var handDecline: ((YourTurn) async throws -> Void)?
    /// The sign-in view open now, and a sign-in item's line when its button didn't go through.
    @Published var signInView: ConnectAppsModel.OpenSignIn?
    @Published private(set) var signInProblem: [String: String] = [:]
    @Published private(set) var coachWaitingClear: CoachWaitingClear?
    /// The chats being set aside now: one call per chat at a time, so a second click sends
    /// nothing until tafs cloud answers.
    @Published private(set) var settingAside: Set<String> = []
    /// Held replies being set aside from Needs you, by taf agent, and why one couldn't be.
    @Published private(set) var replyAsideBusy: Set<String> = []
    @Published private(set) var replyAsideError: [String: String] = [:]
    /// Why the last Set aside wasn't taken, in tafs cloud's words.
    @Published private(set) var setAsideNotDone: String?
    /// Whether Home's parts of Needs you (Coach's chats, sign-ins, replies, steps) have been read: until they are, the page
    /// never says nothing waits, and when Home couldn't be read it says so, never drawing that as none.
    enum HomeRead: Equatable { case notYet, read, unread(why: String) }
    @Published private(set) var homeRead: HomeRead = .notYet
    /// Home couldn't be read: its parts stay as last read, and an empty page says why.
    func homeUnread(_ why: String) { if homeRead != .read { homeRead = .unread(why: why) } }
    /// What Home counted for Needs you (`needs_you`), and the Card unit requests it listed.
    @Published private(set) var homeCount: Int?
    @Published private(set) var homeWords: String?
    @Published private(set) var cardUnits = 0
    /// tafs cloud, for Set aside; nil where nothing is set aside.
    let cloud: CloudClient?
    /// This device's signed read of its connections, sent with Set aside, as the iPad's.
    private let proof: (() async -> String?)?

    let account: AccountClient
    /// Where an approval is signed on this Mac.
    let route: ApprovalRoute
    /// An answer that grants authority on this Mac's security key, through its PIN sheet (`PasskeySession.approveOnce`,
    /// `extraRoom`), set by the window; nil where this Mac has no key, and the card says to approve on another device.
    var answerWithKey: ((HeldCall, Answer) async throws -> Void)?
    /// Any act this Mac's security key approves (`KeyAct`), named in its sheet, set by the window: "Allow this from now
    /// on" confirms KIFF's draft with it. Nil where this Mac has no key.
    var approveWithKey: ((KeyAct, String) async throws -> Data)?
    /// "Allow this from now on", open on a held call (`AllowSheetView`).
    @Published var allow: AllowSheet?
    /// The person confirms before the device key signs a step, as the iPad's `sign(_:reason:)`
    /// does: Touch ID, or the Mac's login password, which every Mac has. Throws when not
    /// confirmed; the prompt's words are tafs cloud's for the answer and the step.
    let confirm: (String) async throws -> Void

    init(account: AccountClient, route: ApprovalRoute, confirm: @escaping (String) async throws -> Void = NeedsYouModel.confirmOwner,
         cloud: CloudClient? = nil, proof: (() async -> String?)? = nil) {
        self.account = account
        self.route = route
        self.confirm = confirm
        self.cloud = cloud
        self.proof = proof
    }

    /// The owner's presence, as the iPad's `authenticate(reason:)` with `.deviceOwnerAuthentication`.
    nonisolated static func confirmOwner(_ reason: String) async throws {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { throw error ?? LAError(.authenticationFailed) }
        guard try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) else { throw LAError(.authenticationFailed) }
    }

    /// The words for a prompt the person closed, as the iPad's `ApprovalReadiness.cancelled`; nil
    /// for any other failure. For a call still waiting (Refuse, Your step), so the request is kept.
    static func cancelled(_ error: Error) -> String? {
        closed(error) ? Words.app("approval.cancelled_nothing_approved_request_kept") : nil
    }

    /// Whether the person closed the prompt, rather than it failing.
    nonisolated static func closed(_ error: Error) -> Bool {
        if error is OwnerPrompt.Closed { return true }
        switch (error as? LAError)?.code {
        case .userCancel?, .systemCancel?, .appCancel?, .userFallback?: return true
        default: return false
        }
    }

    /// `confirmOwner` for Core, which can't read the system's errors: a closed prompt throws
    /// `OwnerPrompt.Closed`, and any other failure as it is.
    nonisolated static func confirmOwnerForCore(_ reason: String) async throws {
        do { try await confirmOwner(reason) } catch where closed(error) { throw OwnerPrompt.Closed() }
    }

    var count: Int {
        if case .loaded(let calls) = state { return calls.count }
        return 0
    }

    /// KIFF's held calls this Mac couldn't read and left out: said under the list, never dropped silently. It goes with
    /// the list it was counted from, and with the session (a new session's model starts at none).
    @Published private(set) var heldUnread = 0
    /// Reads Home again at once, set by the window: after an answer KIFF took, every count that included the call drops
    /// with it (the badge, the sidebar, the Overview), never waiting for the next read.
    var readHomeAgain: () async -> Void = {}

    /// A version just went live on this Mac: Coach's held install of it, if KIFF holds one, is answered Approve once, so it
    /// leaves Needs you, wherever the install came from. On the security key, after its own PIN or touch (a key signs one
    /// message per touch, so it's a second one after the install's); a Mac with no key leaves it for the phone.
    func answerCoachInstall(taf: String, n: Int, coach: String?) async {
        await load()
        guard case .loaded(let calls) = state, let call = HeldCall.coachInstall(in: calls, coach: coach, taf: taf, n: n),
              offersApproveOnce(call, installed: true) else { return }
        await answerOnKey(call, .approveOnce, installed: true)
    }

    func load() async {
        do {
            let read = try await account.heldCallsRead()
            state = .loaded(read.calls)
            heldUnread = read.unread
            readAtNextEnd(read.calls)
        } catch { state = .unread(why: Self.why(error)) }
    }

    /// The read due at the next held call's end (`readAtNextEnd`).
    private var endRead: Task<Void, Never>?

    /// When KIFF's held calls are to be read again: just after the soonest end still ahead, so one nobody can answer any more
    /// leaves Needs you and its count at its end, as on Windows. What leaves is what KIFF stops listing, never what this Mac's
    /// clock says has ended: one KIFF lists past its end has no end ahead, and stays until a read no longer lists it. None when no
    /// end is ahead.
    nonisolated static func nextEnd(_ calls: [HeldCall], now: Date) -> Date? {
        calls.compactMap(\.expiresAt).filter { $0 > now }.min().map { $0.addingTimeInterval(2) }
    }

    private func readAtNextEnd(_ calls: [HeldCall]) {
        endRead?.cancel()
        guard let end = Self.nextEnd(calls, now: Date()) else { endRead = nil; return }
        let wait = UInt64(max(0, end.timeIntervalSinceNow) * 1_000_000_000)
        // Held weakly through a box, a constant: Swift 5.7 refuses a weak `self` in a `@Sendable` closure.
        let me = WeakBox(self)
        endRead = Task { @MainActor in
            try? await Task.sleep(nanoseconds: wait)
            guard !Task.isCancelled, let model = me.object else { return }
            await model.load()
        }
    }

    /// Home's steps, less those answered here that it still lists, as the iPad's `showSteps`;
    /// an answered step Home no longer lists is forgotten.
    func showSteps(_ listed: [YourStep]) {
        answeredSteps.formIntersection(listed.map(\.handoff))
        answeredStillCounted = answeredSteps.count
        steps = listed.filter { !answeredSteps.contains($0.handoff) }
    }

    /// What Home lists for Needs you, as the iPad's `show` (AppModel.swift:2302-2310): its steps,
    /// Coach's waiting chats and Set all aside, its count, and its Card unit requests.
    func show(_ page: Home.Page) {
        homeRead = .read
        showSteps(page.yourSteps)
        coachWaitingListed = page.coachWaiting
        coachWaitingOlder = page.coachWaitingOlder
        coachWaitingClear = page.coachWaitingClear
        repliesWaiting = page.repliesWaiting
        signIns = page.signIns
        yourTurns = page.yourTurns
        order = page.needsYouOrder
        reconnects = page.reconnects
        // How the mascot moves, for every screen: nil keeps the last value read.
        if let motion = page.mascotMotion { ServedLook.motion = motion }
        homeCount = page.needsYouCount
        homeWords = page.needsYouWords
        cardUnits = page.cardUnits
    }

    /// Sign in again on a sign-in item: planque's live view, opened only on planque's own origin.
    func signIn(_ need: SignInNeed) async {
        guard let siteSignIn else { return }
        signInProblem[need.id] = nil
        do {
            let view = try await siteSignIn(need.grant)
            guard view.opens else {
                signInProblem[need.id] = Words.app("error.changed")
                return
            }
            signInView = ConnectAppsModel.OpenSignIn(grant: need.grant, view: view)
        } catch {
            signInProblem[need.id] = NeedsYouModel.why(error)
        }
    }

    /// Where a Your turn's failure is said, under its row.
    static func turnKey(_ turn: YourTurn) -> String { "turn|" + turn.hand }

    /// Opens a step a taf handed its person, or a send it held (Your turn), as the iPhone's `openYourTurn`: planque's live
    /// view, opened only on planque's own origin. The step is done there, and its row leaves when Home says so.
    func openTurn(_ turn: YourTurn) async {
        guard let handView else { return }
        await answerTurn(turn) { [self] in
            let view = try await handView(turn)
            guard view.opens else {
                noteTurnProblem(turn, Words.app("error.changed"))
                return
            }
            signInView = ConnectAppsModel.OpenSignIn(grant: turn.grant, view: view)
        }
    }

    /// Not now on a step or a held send, or OK on one planque couldn't show: signed, nothing kept, and the row goes.
    func declineTurn(_ turn: YourTurn) async {
        guard let handDecline else { return }
        await answerTurn(turn) { [self] in
            try await handDecline(turn)
            yourTurns.removeAll { $0.hand == turn.hand }
        }
    }

    /// One Your turn at a time. A failure is said under its row; 410 means it no longer waits (done, put off or lapsed), so it
    /// leaves the list, and the next read agrees.
    /// A turn's problem, set from an act: a plain call, as Swift 5.7 (macOS 12) refuses a dictionary write inside an async
    /// closure as an `inout` pass of the actor's property.
    private func noteTurnProblem(_ turn: YourTurn, _ why: String) {
        signInProblem[Self.turnKey(turn)] = why
    }

    // `@MainActor`: Swift 5.7 doesn't infer the closure's actor, and the acts set this model's properties (macOS 12's compiler).
    private func answerTurn(_ turn: YourTurn, _ act: @MainActor () async throws -> Void) async {
        guard answeringTurn == nil else { return }
        let key = Self.turnKey(turn)
        signInProblem[key] = nil
        answeringTurn = turn.hand
        defer { answeringTurn = nil }
        do {
            try await act()
        } catch PlanqueClient.PlanqueError.server(410, _, _) {
            yourTurns.removeAll { $0.hand == turn.hand }
        } catch {
            signInProblem[key] = NeedsYouModel.why(error)
        }
    }

    /// Later (soon) or Skip this run (stopped), each a request tafs cloud keeps for everyone on the account. Nothing is
    /// removed here: Home is read again (`reread`), and what it lists is what's left. A skipped item stays until the
    /// sign-in works, holding no more runs, as tafs cloud says.
    func putOff(_ need: SignInNeed, reread: () async -> Void) async {
        guard let cloud else { return }
        signInProblem[need.id] = nil
        do {
            if need.stopped { try await cloud.skipHeldSignIn(taf: need.taf.id) } else { try await cloud.laterSignIn(grant: need.grant, site: need.site) }
        } catch {
            signInProblem[need.id] = NeedsYouModel.why(error)
            return
        }
        await reread()
    }

    /// Coach's waiting chats as Needs you draws them: less the one open in Coach (`onScreen`), and
    /// less those being set aside.
    func coachWaiting(onScreen: String? = nil) -> [CoachWaiting] {
        NeedsYouCount.shown(coachWaitingListed, onScreen: onScreen, settingAside: settingAside)
    }

    /// "Set all aside", above two or more waiting chats, when tafs cloud sent it, as the iPad's `setAllAside`.
    func setAllAside(onScreen: String? = nil) -> CoachWaitingClear? {
        coachWaiting(onScreen: onScreen).count > 1 ? coachWaitingClear : nil
    }

    /// What Needs you's count is made of, as the iPad's `needsYouCount` reads it.
    func countParts(onScreen: String? = nil) -> NeedsYouCount.Parts {
        let shown = coachWaiting(onScreen: onScreen).count
        return NeedsYouCount.Parts(home: homeCount, homeWords: homeWords, held: count, cardUnits: cardUnits, steps: steps.count,
                                   unproven: unproven.count, coachWaiting: shown, coachWaitingHidden: coachWaitingListed.count - shown,
                                   questions: repliesWaiting.count, answeredStillCounted: answeredStillCounted)
    }

    /// Needs you's number in the sidebar and on the Overview, as the iPad's `needsYouCount`.
    func needsYouCount(onScreen: String? = nil) -> Int { NeedsYouCount.count(countParts(onScreen: onScreen)) }

    /// Sets a waiting Coach chat aside, or every one with nil, as the iPad's `setAsideCoach`
    /// (AppModel.swift:7781-7814): tafs cloud's "not now", never an approval, and nothing is
    /// signed: only this device's read of its connections goes with it, as with Coach's thread.
    /// One call per chat at a time. The row goes once tafs cloud says so; a refusal keeps it and
    /// says why, in tafs cloud's words. `done` gets the chats it ended, then the lists are read again.
    /// A held reply set aside from Needs you's row (`CloudClient.setAsideReply`): one at a time per taf; a refusal keeps
    /// the row and says why. `done` reads Home again, so the row goes once tafs cloud says so.
    func setAsideReply(taf: String, agent: String, run: String, done: () async -> Void) async {
        guard let cloud = self.cloud, !replyAsideBusy.contains(agent) else { return }
        replyAsideBusy.insert(agent)
        defer { replyAsideBusy.remove(agent) }
        do {
            try await cloud.setAsideReply(taf, run: run)
            replyAsideError[agent] = nil
            await done()
        } catch {
            replyAsideError[agent] = Self.why(error)
        }
    }

    func setAside(_ session: String?, done: (Set<String>) async -> Void = { _ in }) async {
        guard let cloud = self.cloud else { return }
        // Set all aside ends every chat tafs cloud listed, so it's guarded by all of them.
        let sessions = session.map { Set([$0]) } ?? Set(coachWaitingListed.map(\.session))
        guard !sessions.isEmpty, settingAside.isDisjoint(with: sessions) else { return }
        settingAside.formUnion(sessions)
        setAsideNotDone = nil
        let make = proof
        var signed: String?
        if let make { signed = await make() }
        let answer: CoachSetAside
        do {
            answer = try await cloud.setAsideCoach(session, proof: signed)
        } catch {
            settingAside.subtract(sessions)
            setAsideNotDone = Self.why(error)
            return
        }
        settingAside.subtract(sessions)
        let ended = Set(answer.setAside)
        coachWaitingListed.removeAll { ended.contains($0.session) }
        await done(ended)
    }

    /// Whether this Mac can answer a step, as the iPad's `canAnswerSteps`: KIFF checks the device
    /// key's signature, so the session must hold it, and the person must answer the account's
    /// holds (KIFF's `holds.answer`).
    func canAnswerSteps(answersHolds: Bool) -> Bool { answersHolds && account.signMessage != nil }

    /// Whether a step's card still shows, as the iPad's `canAnswer(step:)`: not answered or ended
    /// here, while a list read before that may still carry it.
    func canAnswer(step handoff: String) -> Bool { !answeredSteps.contains(handoff) }

    /// The step `handoff` waits on as Home lists it, as the iPad's `yourStep(_:)`: Home's carries
    /// the vendor's link when tafs cloud vouched for it, a request's own never does.
    func listedStep(_ handoff: String) -> YourStep? { steps.first { $0.handoff == handoff } }

    /// Starts an answer that sign-out can stop (`cancelAnswers`).
    func startAnswer(_ step: YourStep, done: Bool, answersHolds: Bool, onNeedsYou: Bool = false, answered: @escaping () async -> Void = {}) {
        guard stepAnswers[step.handoff] == nil else { return }
        stepAnswers[step.handoff] = Task { [weak self] in
            await self?.answer(step, done: done, answersHolds: answersHolds, onNeedsYou: onNeedsYou, answered: answered)
            self?.stepAnswers[step.handoff] = nil
        }
    }

    /// Stops every answer on its way: the session is ending, as the iPad's `accountGeneration`.
    func cancelAnswers() {
        stepAnswers.values.forEach { $0.cancel() }
        stepAnswers = [:]
    }

    /// Answers a step a taf handed its owner, "done" or "skipped", as the iPad's `answerYourStep`:
    /// the hand-off is read from KIFF first, for the version signed; one KIFF no longer waits on
    /// isn't sent. The person confirms (Touch ID or the Mac's password), then the device key
    /// signs `kiff.handoff.v1`: never the approval key. An answer whose session ended stops after
    /// each step. `answered` reads the lists again after.
    func answer(_ step: YourStep, done: Bool, answersHolds: Bool = true, onNeedsYou: Bool = false, now: Date = Date(),
                answered: () async -> Void = {}) async {
        guard !answeringSteps.contains(step.handoff), !answeredSteps.contains(step.handoff) else { return }
        guard canAnswerSteps(answersHolds: answersHolds), let signMessage = account.signMessage else {
            stepNotAnswered = Words.app(account.signMessage == nil ? "needs_you.sign_in_again_to_answer" : "needs_you.answer_in_kiff")
            return
        }
        answeringSteps.insert(step.handoff)
        defer { if !Task.isCancelled { answeringSteps.remove(step.handoff) } }
        stepNotAnswered = nil
        let answer = done ? "done" : "skipped"
        let current: Handoff
        do {
            current = try await account.handoff(step.handoff)
        } catch {
            if !Task.isCancelled { stepNotAnswered = Words.app("needs_you.your_step.not_answered", ["why": Self.answerRefusedWords(error)]) }
            return
        }
        guard !Task.isCancelled else { return }
        guard current.status.isEmpty || current.status == "waiting" else {
            stepNotAnswered = Words.app("needs_you.your_step.ended")
            drop(step)
            return
        }
        let at = SigningTime.next(now: now)
        let message = KIFFMessage.handoff(tenant: account.session.tenant, handoffID: current.id, answer: answer, version: current.version, signedAt: at)
        let value: String
        do {
            // The prompt is tafs cloud's words for the answer and the step: "Done · Approve the transfer to Acme".
            try await confirm([done ? step.words.done : step.words.skip, step.what].filter { !$0.isEmpty }.joined(separator: " · "))
            guard !Task.isCancelled else { return }
            value = try signMessage(message)
        } catch {
            guard !Task.isCancelled else { return }
            stepNotAnswered = Self.cancelled(error) ?? Words.app("needs_you.your_step.not_answered_unconfirmed")
            return
        }
        guard !Task.isCancelled else { return }
        do {
            try await account.answerHandoff(current.id, answer: answer, signedAt: at, signature: value)
        } catch let refusal as StepRefusal where refusal.status == 409 {
            // Answered meanwhile, on another device, or ended: nothing more to do here.
            if !Task.isCancelled { stepNotAnswered = Words.app("needs_you.your_step.ended"); drop(step) }
            return
        } catch {
            if !Task.isCancelled { stepNotAnswered = Words.app("needs_you.your_step.not_answered", ["why": Self.answerRefusedWords(error)]) }
            return
        }
        guard !Task.isCancelled else { return }
        drop(step)
        await answered()
        // Done on Needs you, not the taf's own page: back to the chat that asked, when tafs cloud named it (as the iPad's).
        if done, onNeedsYou, let taf = step.taf?.id, !taf.isEmpty, !step.session.isEmpty {
            backTo = HeldContinue.AskingChat(taf: taf, session: step.session)
        }
    }

    /// Takes an answered or ended step off Needs you at once, while Home still lists it.
    private func drop(_ step: YourStep) {
        answeredSteps.insert(step.handoff)
        if steps.contains(where: { $0.handoff == step.handoff }) { answeredStillCounted += 1 }
        steps.removeAll { $0.handoff == step.handoff }
    }

    /// Why KIFF didn't take an answer, in words, never its code, as the iPad's
    /// `answerRefusedWords`: KIFF's `error`, else its `reason`, in the iPad's words; else "KIFF
    /// didn't take the answer" with the app's own line for the status (`PlainError.words`).
    static func answerRefusedWords(_ error: Error) -> String {
        if let refusal = error as? StepRefusal {
            if let key = refusal.error.flatMap({ refusalKeys[$0] }) ?? refusal.reason.flatMap({ refusalKeys[$0] }) { return Words.app(key) }
            // A 401 from KIFF is the iPad's `KIFFError.unauthorized` (KIFFClient.swift:1586), whose
            // words are `error.signed_out` (:34): it never reaches `PlainError`.
            if refusal.status == 401 { return Words.app("needs_you.refused.other", ["why": Words.app("error.signed_out")]) }
            return Words.app("needs_you.refused.other", ["why": Words.app(StepRefusal.plainKey(status: refusal.status))])
        }
        if case KIFFError.refused(let status, let code) = error {
            if let key = refusalKeys[code] { return Words.app(key) }
            // KIFF's own refusal reads as the iPad's `KIFFError.server`'s `PlainError.words(status:)`: the app's line
            // for its status, never KIFF's code, which is for the log. A 401 is the iPad's `.unauthorized`. A status of 0
            // is this app's own refusal before anything was sent, whose words are `why`'s.
            if status == 401 { return Words.app("needs_you.refused.other", ["why": Words.app("error.signed_out")]) }
            if status != 0 { return Words.app("needs_you.refused.other", ["why": Words.app(StepRefusal.plainKey(status: status))]) }
        }
        return Words.app("needs_you.refused.other", ["why": why(error)])
    }

    static let refusalKeys = [
        "self_review": "needs_you.refused.self_review", "separation_of_duties_role": "needs_you.refused.approver_only",
        "separation_of_duties_key": "needs_you.refused.signed_in_approver", "card_changer": "needs_you.refused.card_changer",
        "hold_check_unavailable": "needs_you.refused.check_unavailable", "role_forbidden": "needs_you.refused.role",
    ]

    /// Reads "Did this happen?" from KIFF, for someone who answers held calls, as the iPad's
    /// `loadUnproven`. A read that fails keeps the list: it's read again next time.
    /// The model lives and dies with the signed-in window, so a read that ends after a sign-out
    /// lands on a model no longer shown: the iPad's `gen == accountGeneration` check comes to that.
    func loadUnproven(answersHolds: Bool) async {
        guard answersHolds, let calls = try? await account.didThisHappen() else { return }
        unproven = calls
    }

    /// The answer to "Did this happen?", on the security key, as the iPad's `answerHappened`: KIFF's approval route, so
    /// the key approves this one answer (`KeyAct.happened`), named in its sheet as the iPad's prompt ("Say it happened:
    /// {title}"). Then the call leaves the list and the list is read again: KIFF's list is the truth. A closed sheet
    /// sends nothing and says nothing; "Approve on your phone instead" says to approve on another device; KIFF's refusal
    /// reads the list again too, and says why in the app's words while the call is still listed. One answer at a time,
    /// as the held calls'.
    func answerHappened(_ call: Unproven, happened: Bool) async {
        guard let approveWithKey, answering == nil else { return }
        let key = Self.happenedKey(call)
        answering = key
        defer { answering = nil }
        let act = KeyAct.happened(proposal: call.proposal, happened)
        do {
            _ = try await approveWithKey(act, act.title(Words.app, device: call.title))
            notTaken[key] = nil
            unproven.removeAll { $0.proposal == call.proposal }
            await loadUnproven(answersHolds: true)
            await readHomeAgain()
        } catch is CancellationError {
            notTaken[key] = nil
        } catch is ApproveOnPhone {
            notTaken[key] = Self.why(ApproveOnPhone())
        } catch {
            // KIFF's refusal: the list is read again, so a call answered elsewhere ("already answered") leaves at once;
            // its line is said after the read, which keeps it while the call is still listed.
            let line = Self.answerRefusedWords(error)
            if case KIFFError.refused(let status, _) = error, status != 0 { await loadUnproven(answersHolds: true) }
            notTaken[key] = unproven.contains { $0.proposal == call.proposal } ? line : nil
        }
    }

    /// Whether "Did this happen?" offers Yes and No: for someone who answers held calls, on a Mac that approves with
    /// its security key. Elsewhere the card says to approve on another device, or nothing.
    func offersHappened(answersHolds: Bool) -> Bool { answersHolds && approveWithKey != nil }

    /// A "Did this happen?" answer's key in `answering` and `notTaken`, apart from the held calls' ids.
    nonisolated static func happenedKey(_ call: Unproven) -> String { "happened:\(call.proposal)" }

    /// Refuses a call, then reads the list again: KIFF's list is the truth, not this screen's.
    /// The person confirms first, Touch ID or the Mac's password, as the iPad's `answer(_:with:)`
    /// signs with `signer.sign(_:reason:)`: "Answer {summary}". A prompt the person closed keeps
    /// the call ("Cancelled. Nothing was approved"); any other failure says it wasn't sent for
    /// want of a confirmation. Neither signs nor sends.
    func refuse(_ call: HeldCall, nextStep: String? = nil) async {
        answering = call.id
        defer { answering = nil }
        do {
            try await account.refuse(call, nextStep: nextStep) {
                try await self.confirm(Words.app("needs_you.prompt.answer", ["summary": call.title ?? call.action]))
            }
            notTaken[call.id] = nil
            _ = await goOn(call, goesBack: false)
            await load()
            await readHomeAgain()
        } catch let unconfirmed as Unconfirmed {
            notTaken[call.id] = Self.cancelled(unconfirmed.error) ?? Words.app("common.not_sent_unconfirmed")
        } catch {
            // Only KIFF's refusal reads "KIFF didn't take the answer", as the iPad's
            // `answerRefusedWords` (AppModel.swift:2994); a prompt's words are its own (:2972-2979).
            notTaken[call.id] = Self.answerRefusedWords(error)
        }
    }

    /// Approve once, on the security key, as the iPad's `answer(_:with: .approveOnce)`: one approval for this one call,
    /// then the list read again. A closed sheet sends nothing and says nothing; "Approve on your phone instead" says to
    /// approve on another device; anything else says KIFF didn't take it, with why.
    func approveOnce(_ call: HeldCall) async { await answerOnKey(call, .approveOnce) }

    /// Extra room, on the security key, as the iPad's `answer(_:with: .extraRoom)`: KIFF's `change-card` for this one call,
    /// over a total approving once can't pass. Then as Approve once.
    func extraRoom(_ call: HeldCall) async { await answerOnKey(call, .changeCard) }

    private func answerOnKey(_ call: HeldCall, _ answer: Answer, installed: Bool = false) async {
        // A call partly read is never approved or given room, whichever way the answer came: its card offers neither.
        guard let answerWithKey, answer.grants, answering == nil, !call.partlyRead, named(call) else { return }
        // A held install is approved only once its version is live here (`answerCoachInstall`), never from its card: that
        // would tell Coach "approved" for a version that isn't live, as Android refuses it.
        guard !call.isInstall || installed else {
            notTaken[call.id] = Words.app("needs_you.install_from_card")
            return
        }
        // A fill in Chrome is allowed only with the phone's release: nothing is asked or sent here.
        guard !call.fillsInChrome else {
            notTaken[call.id] = Self.why(ApproveOnPhone())
            return
        }
        answering = call.id
        defer { answering = nil }
        do {
            try await answerWithKey(call, answer)
            notTaken[call.id] = nil
            // Approved on Needs you: back to the chat that asked, once the lists are read again (the pill counts what's
            // left). A version installed on its taf's page stays there.
            let back = await goOn(call, goesBack: answer.grants && !installed)
            await load()
            await readHomeAgain()
            if let back { backTo = back }
        } catch is CancellationError {
            notTaken[call.id] = nil
        } catch is ApproveOnPhone {
            notTaken[call.id] = Self.why(ApproveOnPhone())
        } catch {
            notTaken[call.id] = Self.answerRefusedWords(error)
        }
    }

    /// Once KIFF took an answer to a held call, the run that paused on it is asked to go on now (`HeldContinue`, as the
    /// iPad's `continueHeld` and Windows'), not only when KIFF's alert reaches tafs cloud. A run that had already ended
    /// says so at the top of Needs you, in tafs cloud's words; one KIFF's alert already continued says nothing.
    /// The chat to go back to, when `goesBack` and tafs cloud named one the rule allows (`HeldContinue.backTo`).
    private func goOn(_ call: HeldCall, goesBack: Bool) async -> HeldContinue.AskingChat? {
        runNotContinued = nil
        guard let cloud, let taf = tafOf(call.subject) else { return nil }
        do {
            let chat = try await cloud.continueHeld(taf: taf, hold: call.id)
            return goesBack ? HeldContinue.backTo(chat, heldBy: taf) : nil
        } catch {
            runNotContinued = HeldContinue.said(Words.app, summary: call.summary, error: error)
            return nil
        }
    }

    // MARK: Approve once, asked of the phone (the design for approving from a computer: M1-M3)

    /// The asks on held calls' cards, by the call's id: each as last read (`PhoneAsk`).
    @Published private(set) var phoneAsks: [String: PhoneAsk.State] = [:]
    /// Whether this session asks its phone (KIFF's `phone`, from Account's `me`), set by the window.
    var mayAskPhone: () -> Bool = { false }
    /// The one ask of the phone each card waits on.
    private var askers: [String: PhoneAsk] = [:]

    /// Whether this card offers Approve once by asking the phone: a Mac with no key here, on a session that asks its
    /// phone, for a call the phone can approve whole, with no ask waiting on it.
    func offersAsk(_ call: HeldCall) -> Bool {
        route == .phoneOrPasskey && answerWithKey == nil && account.sign != nil && named(call)
            && HeldAsk.offers(call, mayAsk: mayAskPhone()) && phoneAsks[call.id].map { HeldAsk.asksAgain($0.shown) } ?? true
    }

    /// Asks the phone to approve `call` once: the ask names the hold and nothing of it, signed by the device key with
    /// nothing asked of the person (`Ask.approveOnce`). The card then waits on it (M2); approved on the phone, the list is
    /// read again, and the call leaves it as any answered one does.
    func askPhone(_ call: HeldCall) async {
        let id = call.id
        guard offersAsk(call), answering == nil, askers[id]?.waits != true,
              let calls = PhoneAsk.Calls.session(account, ask: { Ask.approveOnce(heldID: id) }) else { return }
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.askers[id] === made },
                             changed: { [weak self] in
                                 guard let self, let made, self.askers[id] === made else { return }
                                 self.phoneAsks[id] = made.state
                                 if made.sending { self.answering = id } else if self.answering == id { self.answering = nil }
                             }, state: phoneAsks[id])
        made = asker
        askers[id] = asker
        if await asker.ask() == .approved { await load() }
    }

    /// Withdraws the open ask on `call` (M2's Cancel). KIFF counts it as a miss; the reply stays held.
    func cancelAsk(_ call: HeldCall) async {
        await askers[call.id]?.cancel()
    }

    /// Whether this card offers Approve once: KIFF allows it for the call, and this Mac approves with its key.
    /// Never for a step that fills a field in Chrome: that needs the phone's release, which this Mac can't make. Never on
    /// the card of a held install either: it's installed from its taf's card, and the version going live answers it
    /// (`installed`, from `answerCoachInstall`).
    func offersApproveOnce(_ call: HeldCall, installed: Bool = false) -> Bool {
        call.approvableOnce && call.accountingVersion != nil && answerWithKey != nil && !call.fillsInChrome && !call.purchaseUnreadable
            && (!call.isInstall || installed) && named(call)
    }

    /// Whether this card offers Extra room, as the iPad's: over a total approving once can't pass, for someone who
    /// manages the Cards (KIFF's `cards.manage`), on a Mac that approves with its key.
    func offersExtraRoom(_ call: HeldCall, managesCards: Bool) -> Bool {
        // Never on a purchase: its room is the case's, approved once (the purchase approval design, "Extra room is never offered").
        !call.canApproveOnce && managesCards && call.accountingVersion != nil && answerWithKey != nil && !call.fillsInChrome && !call.partlyRead
            && call.purchase == nil && !call.purchaseUnreadable && !call.isInstall && named(call)
    }

    static func why(_ error: Error) -> String {
        switch error {
        case is ApproveOnPhone: return Words.app("approval.device_can_not_approve_approve")
        // planque wants a window this Mac didn't hold: the phone does it.
        case PlanqueClient.PlanqueError.windowRequired: return Words.app("approval.device_can_not_approve_approve")
        case let refusal as CloudRefusal: return refusal.why(Words.app)
        // KIFF no longer accepts the sign-in: its words, never KIFF's code ("unauthorized"). The window
        // ends and sign-in opens (`SessionWatch`).
        case KIFFError.refused(401, _): return Words.app("error.signed_out")
        case KIFFError.refused(_, let code) where !code.isEmpty: return code
        case KIFFError.refused(let status, _): return String(status)
        case let error as KIFFError: return String(describing: error)
        default: return error.localizedDescription
        }
    }
}

/// Needs you: each held call in KIFF's words and the taf's, with its answers, as the iPad's
/// `HeldCallCard`.
struct NeedsYouView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: NeedsYouModel
    /// The person's tafs: a call's header names its taf, by the KIFF agent it acts as.
    var tafs: [Home.Taf] = []
    /// The time the countdowns start from; the live view ticks every second from it.
    var now: Date?
    /// Whether this person answers the account's held calls (KIFF's `holds.answer`).
    var answersHolds = true
    /// Whether this person manages the account's Cards (KIFF's `cards.manage`): the over-total line says they can give
    /// extra room.
    var managesCards = true
    /// Whether "Allow this from now on" is live for this account (tafs cloud lists `holds.allow`).
    var allowIsLive = false
    /// Opens a taf where its door knocks are answered: its Activity.
    var openKnocks: (Home.Taf) -> Void = { _ in }
    /// The held purchases whose lines are open (Show more): closed each time Needs you is drawn anew, never remembered.
    @State private var purchaseOpen: Set<String> = []
    /// Purchases drawn with their lines open from the start: a screenshot's, as a tap on Show more would leave them.
    var linesOpenAtStart: Set<String> = []
    /// Reads the lists again once a step is answered: the taf's run goes on.
    var answered: () async -> Void = {}
    /// Whether this person may use Coach: a waiting chat's Open Coach is theirs alone.
    var mayUseCoach = false
    /// Opens Coach on a waiting chat.
    var openCoach: (CoachWaiting) -> Void = { _ in }
    /// Coach on its own list of chats, from the line of setups not finished that waited more than a day.
    var openCoachChats: () -> Void = {}
    /// Back to the chat that asked, once an approval here went through (`NeedsYouModel.backTo`).
    var backToChat: (HeldContinue.AskingChat) -> Void = { _ in }
    /// Open on a taf's question: the taf, on the chat its run waits in.
    var openReply: (ReplyWaiting) -> Void = { _ in }
    /// A reconnect's Sign in again: that connection's own, in Connect apps (`SignInAgain`), on its Apps tab.
    var openSignInAgain: (SignInAgain) -> Void = { _ in }
    /// What follows chats set aside: Coach leaves them, and the lists are read again.
    var setAsideDone: (Set<String>) async -> Void = { _ in }
    /// Alerts on this Mac: in a `PUSH=1` build, `AlertsCard` offers them while they're off.
    var alerts: AlertsModel?
    @Environment(\.openURL) private var openURL
    /// The held calls whose Details the person folded away: open by default, since a held browser
    /// call's steps are what the person reads before approving.
    @State private var folded: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(words.line("needs_you.title")).font(Theme.display(34)).foregroundColor(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let alerts, alerts.pushes, answersHolds { AlertsCard(model: alerts) }
                if let why = model.stepNotAnswered {
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                }
                if let why = model.runNotContinued {
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("needs-you.run-not-continued")
                }
                // Coach's Set all aside, over every waiting chat at once, and why the last one wasn't taken: above the list.
                coachWaitingHead
                // Every card that waits, in one list, in Home's one order (`needs_you_order`), newest first; with none from Home,
                // in the page's own order, as before (`NeedsYouOrder.arrange`).
                ForEach(parts) { part($0) }
                switch model.state {
                case .loading:
                    ProgressView().controlSize(.small)
                case .unread(let why):
                    Text(words.line("needs_you.request_not_read", ["why": why])).font(.system(size: 14)).foregroundColor(Theme.no)
                case .loaded(let calls) where calls.isEmpty && knocked.isEmpty && model.heldUnread == 0:
                    if model.unproven.isEmpty, model.steps.isEmpty, model.coachWaiting().isEmpty, model.repliesWaiting.isEmpty, model.signIns.isEmpty,
                       model.yourTurns.isEmpty, model.reconnects.isEmpty {
                        // "Nothing is waiting" only once Home's parts are read too; until then not yet, and a Home that
                        // couldn't be read says so.
                        switch model.homeRead {
                        case .read: nothing
                        case .notYet: ProgressView().controlSize(.small).accessibilityIdentifier("needs_you.home_not_yet")
                        case .unread(let why):
                            Text(words.line("common.could_not_read_why", ["what": words("needs_you.title"), "why": why]))
                                .font(.system(size: 14)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("needs_you.home_unread")
                        }
                    }
                case .loaded:
                    // Held calls this Mac couldn't read: how many, and that none goes ahead without the owner.
                    if model.heldUnread > 0 {
                        Text(words.lineCount("needs_you.held_unread", model.heldUnread)).font(.system(size: 13)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("needs_you.held_unread")
                    }
                }
                // A knock at a taf's door waits for the owner too, after the held calls, as on the
                // iPad (NeedsYouView.swift:21, 33): its count is Home's, so the rows show whether
                // KIFF's list has been read or not.
            }
            .padding(28)
            .pageColumn(.lists)
        }
        .background(Theme.background)
        // "Allow this from now on", over Needs you, while it's open on a call.
        .sheet(isPresented: Binding(get: { model.allow != nil }, set: { if !$0 { model.allow = nil } })) {
            AllowSheetView(model: model).environment(\.words, words)
        }
        // Sign in again: planque's live view until Close; then Home is read again, so the item follows its check.
        .sheet(item: $model.signInView) { open in
            SiteSignInSheet(view: open.view) { Task { model.signInView = nil; await answered() } }
                .environment(\.words, words)
        }
        .task {
            await model.load()
            await model.loadUnproven(answersHolds: answersHolds)
        }
        // An approval here went through and named the chat that asked: the window opens it, once.
        .onChange(of: model.backTo) { chat in
            guard let chat else { return }
            model.backTo = nil
            backToChat(chat)
        }
    }

    /// Coach's waiting chats, as the iPad's: tafs cloud's words, its way in, and Set aside; why
    /// the last Set aside wasn't taken over them.
    @ViewBuilder private var coachWaitingHead: some View {
        if let why = model.setAsideNotDone {
            Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
        if let clear = model.setAllAside() { SetAllAsideButton(model: model, clear: clear, done: setAsideDone) }
        // The setups with Coach not finished that waited more than a day: one line in tafs cloud's words, counted nowhere, and
        // Coach's own list of chats for whoever may use Coach.
        if let older = model.coachWaitingOlder {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: older.line).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if mayUseCoach {
                    Button(older.open) { openCoachChats() }
                        .buttonStyle(OutlineButtonStyle())
                        .accessibilityIdentifier("needs_you.coach_waiting_older")
                }
            }
        }
    }

    /// One card that waits, by its kind.
    enum Part: Identifiable {
        case step(YourStep), coach(CoachWaiting), reply(ReplyWaiting), turn(YourTurn), signIn(SignInNeed), reconnect(Reconnect)
        case unproven(Unproven), held(HeldCall), knock(Home.Taf)

        var id: String {
            switch self {
            case .step(let s): return "step|" + s.id
            case .coach(let c): return "coach|" + c.id
            case .reply(let r): return "reply|" + r.id
            case .turn(let t): return "turn|" + t.list + "|" + t.id
            case .signIn(let n): return "sign_in|" + n.id
            case .reconnect(let r): return "reconnect|" + r.id
            case .unproven(let u): return "unproven|" + u.id
            case .held(let h): return "held|" + h.id
            case .knock(let t): return "knock|" + t.id
            }
        }

        /// Where Home's order names it (tafs cloud's lists and ids); none for what the order doesn't name.
        var refs: [NeedsYouRef] {
            switch self {
            case .step(let s): return [NeedsYouRef(list: "your_steps", id: s.handoff)]
            case .coach(let c): return [NeedsYouRef(list: "coach_waiting", id: c.id)]
            case .reply(let r): return [NeedsYouRef(list: "replies_waiting", id: r.id)]
            case .turn(let t): return [NeedsYouRef(list: t.list, id: t.hand)]
            case .signIn(let n): return [NeedsYouRef(list: "sign_ins", id: n.orderID)]
            case .reconnect(let r): return [NeedsYouRef(list: "reconnects", id: r.id)]
            case .unproven: return []
            // A held call, or a request for room on a Card, by KIFF's id, as the order names either.
            case .held(let h): return [NeedsYouRef(list: NeedsYouOrder.kiffHeld, id: h.id), NeedsYouRef(list: "card_unit_exceptions", id: h.id)]
            // A taf's door row stands for each of its held replies, by its run: placed at the first the order names.
            case .knock(let t): return (t.doors ?? []).compactMap(\.replyRun).map { NeedsYouRef(list: "doors", id: $0) }
            }
        }

        /// KIFF's own and the newest, drawn first when the order doesn't name it yet: "Did this happen?", and a held call.
        var newest: Bool {
            switch self {
            case .unproven, .held: return true
            default: return false
            }
        }
    }

    /// Every card that waits, in the page's own order (steps, Coach, the taf's questions, the browser's hand-overs, sign-ins,
    /// what to sign in to again, "Did this happen?", KIFF's held calls, the doors), put in Home's order where it sends one.
    private var parts: [Part] {
        var drawn: [Part] = model.steps.map(Part.step) + model.coachWaiting().map(Part.coach) + model.repliesWaiting.map(Part.reply)
        drawn += model.yourTurns.map(Part.turn) + model.signIns.map(Part.signIn) + model.reconnects.map(Part.reconnect)
        drawn += model.unproven.map(Part.unproven)
        if case .loaded(let calls) = model.state { drawn += calls.map(Part.held) }
        drawn += knocked.map(Part.knock)
        return NeedsYouOrder.arrange(model.order, drawn.map { (refs: $0.refs, newest: $0.newest, item: $0) })
    }

    @ViewBuilder private func part(_ p: Part) -> some View {
        switch p {
        case .step(let s): YourStepCard(model: model, step: s, answersHolds: answersHolds, answered: answered, onNeedsYou: true)
        case .coach(let c): CoachWaitingCard(model: model, waiting: c, mayUseCoach: mayUseCoach, open: openCoach, done: setAsideDone)
        case .reply(let r): ReplyWaitingCard(waiting: r, open: openReply)
        case .turn(let t): YourTurnCard(model: model, turn: t)
        case .signIn(let n): SignInNeedCard(model: model, need: n, reread: answered)
        case .reconnect(let r): ReconnectCard(reconnect: r) { openSignInAgain(SignInAgain(r)) }
        case .unproven(let u): happened(u)
        case .held(let h): card(h)
        case .knock(let t): knockRow(t)
        }
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Board 6, nothing waiting (docs/window.md › Illustrations), above its words.
            Illustration.nothingWaiting.frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 6) {
                Text(words.line("needs_you.nothing")).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                Text(words.line("needs_you.empty_hint")).font(.system(size: 14)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        }
    }

    /// "Did this happen?", as the iPad's `DidThisHappenCard`: KIFF's words for the call (else its
    /// title and amount) and for why it asks. The answer is an approval: on a Mac with its security key, No and Yes
    /// (`NeedsYouModel.answerHappened`); elsewhere, for someone who answers held calls, it says to approve on another
    /// device, the iPad's line where an approval can't be made (`Biometry.short`).
    private func happened(_ call: Unproven) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(words.line("record.did_this_happen.title")).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
            Text(verbatim: call.words ?? call.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if call.words == nil, let money = call.money {
                Text(verbatim: Self.amount(money, words: words)).font(.system(size: 15)).foregroundColor(Theme.ink)
            }
            if let why = call.statusWords {
                Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            if model.offersHappened(answersHolds: answersHolds) {
                // The iPad's two answers, No then Yes, on the security key, with what No does under them.
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Button(words.line("record.did_this_happen.no")) { Task { await model.answerHappened(call, happened: false) } }
                            .buttonStyle(OutlineButtonStyle())
                            .accessibilityIdentifier("happened.no")
                        Button(words.line("record.did_this_happen.yes")) { Task { await model.answerHappened(call, happened: true) } }
                            .buttonStyle(PrimaryButtonStyle())
                            .accessibilityIdentifier("happened.yes")
                        if model.answering == NeedsYouModel.happenedKey(call) { ProgressView().controlSize(.small) }
                    }
                    .disabled(model.answering != nil)
                    Text(words.line("record.did_this_happen.what_no_does")).font(.system(size: 12)).foregroundColor(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true)
                    if let line = model.notTaken[NeedsYouModel.happenedKey(call)] {
                        Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.no)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if Self.saysCantApprove(answersHolds: answersHolds, route: model.route) {
                Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("happened.\(call.proposal)")
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.amber.opacity(0.4)))
        .accessibilityElement(children: .contain)
    }

    /// An amount as the iPad's `Money.formatted`: with its unit, or saying it has none.
    static func amount(_ money: TafCard.Amount, words: Words) -> String {
        let figure = money.written(language: words.language)
        return money.unit == nil ? words("card.no_currency", ["amount": figure]) : figure
    }

    /// Where the iPad's `ApprovalGate` shows `ApprovalNotReady`: someone who answers held calls,
    /// on a Mac that approves elsewhere, as the held calls' card says it. A Mac with its own
    /// approval key gets no line: its security key answers there (`offersHappened`).
    static func saysCantApprove(answersHolds: Bool, route: ApprovalRoute) -> Bool {
        answersHolds && route == .phoneOrPasskey
    }

    /// The tafs with knocks at their doors, as Home counts them (`NeedsYouView.knocks`).
    /// The tafs with replies waiting at their doors: each opens where they're answered. A knock waits on nothing of the
    /// owner's, so it's no row here (`TafDoors.waitsInNeedsYou`): it stays on the door's light and in the doors list.
    private var knocked: [Home.Taf] { tafs.filter { TafDoors.waitsInNeedsYou($0.doors) } }

    /// A taf's knocks, as the iPad's row: its avatar, its name and how many knocked, opening it
    /// where they're answered.
    private func knockRow(_ taf: Home.Taf) -> some View {
        HStack(spacing: 12) {
            Button { openKnocks(taf) } label: {
                HStack(spacing: 10) {
                    TafAvatar(name: taf.name, color: taf.color, size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: taf.name).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                        // The held reply in its newest line, as its notification said it (tafs cloud's words).
                        if let line = TafDoors.heldReplies(taf.doors).line {
                            Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        }
                        if let why = model.replyAsideError[taf.kiffAgent] {
                            Text(verbatim: why).font(.system(size: 12)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(words("needs_you.opens_where_you_answer", ["taf": taf.name]))
            // Set aside, tafs cloud's words, beside the row and never inside it: it sends nothing and keeps the reply in
            // the doors list. Drawn only when Home serves its run and words.
            if let aside = TafDoors.heldReplies(taf.doors).aside, let id = taf.tafID {
                Button(aside.words) { Task { await model.setAsideReply(taf: id, agent: taf.kiffAgent, run: aside.run, done: answered) } }
                    .buttonStyle(.plain).foregroundColor(Theme.blue).font(.system(size: 13))
                    .disabled(model.replyAsideBusy.contains(taf.kiffAgent))
                    .accessibilityIdentifier("needs_you.reply.set-aside")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.amber.opacity(0.4)))
    }

    /// The call's arguments, every one in full, one line each with nested values indented below their
    /// name (`HeldArguments.lines`, kiff/tafs `contracts/held-arguments.json`): never shortened to "…".
    private func details(_ call: HeldCall) -> some View {
        let open = !folded.contains(call.id)
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if open { folded.insert(call.id) } else { folded.remove(call.id) }
            } label: {
                Text(words.line(open ? "needs_you.details_open" : "needs_you.details_closed"))
                    .font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("held-details")
            if open {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(call.argumentLines.enumerated()), id: \.offset) { _, line in
                        Text(verbatim: line).font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.soft.opacity(0.08)))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func card(_ call: HeldCall) -> some View {
        let taf = tafs.first { $0.kiffAgent == call.subject }
        return VStack(alignment: .leading, spacing: 12) {
            // The taf, and the time left to answer, counted down every second.
            HStack(spacing: 10) {
                if let taf {
                    RoundedRectangle(cornerRadius: 32 * 0.3, style: .continuous).fill(Theme.tafColor(taf.color)).frame(width: 32, height: 32)
                        .overlay(Text(verbatim: String(taf.name.prefix(1)).uppercased()).font(.system(size: 16, weight: .bold, design: .rounded)).foregroundColor(.white))
                        .accessibilityHidden(true)
                }
                // The taf's whole name, wrapped, never cut short (the design book's page 3).
                Text(verbatim: taf?.name ?? (model.isCoach(call.subject) ? words.line("coach.title") : words.line("needs_you.a_taf"))).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if let expires = call.expiresAt {
                    if let now {
                        countdown(expires, at: now)
                    } else {
                        TimelineView(.periodic(from: Date(), by: 1)) { context in countdown(expires, at: context.date) }
                    }
                }
            }
            if let purchase = call.purchase {
                purchaseBody(call, purchase)
            } else if call.purchaseUnreadable {
                // A purchase this app can't read: its name only, and nothing to sign here.
                Text(verbatim: call.summary).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                callBody(call)
            }
            answers(call)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.amber.opacity(0.4)))
        .accessibilityElement(children: .contain)
        // A request's buttons as wide as their words where the card is wide (design/card-on-a-computer).
        .requestButtonsFit()
    }

    /// A held call's own lines: what it moves, what it is, why KIFF held it, the taf's words and the arguments.
    @ViewBuilder private func callBody(_ call: HeldCall) -> some View {
            // What it moves, KIFF's own words when it read them (`moves`), else that it couldn't; with no `moves`, KIFF's
            // numbers as before. Then what it is.
            if let moves = call.moves, moves.read, let text = moves.text {
                Text(verbatim: text).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                    .accessibilityLabel(words.line("needs_you.moves", ["amount": text])).accessibilityIdentifier("held.amount")
            } else if call.moves?.read == false {
                Text(verbatim: words.line("needs_you.moves_unread")).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.amberText)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("held.amount-unread")
            } else if let amount = call.amount {
                Text(verbatim: amount.written(language: words.language)).font(.system(size: 44, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
            }
            // With no amount, what the taf asks to do leads, at an action's size, so an identifier never reads as supporting
            // text (the design book's page 3); wrapped whole, never cut short.
            Text(verbatim: call.summary).font(.system(size: Self.leadsWithMoney(call) ? 16 : 22, weight: Self.leadsWithMoney(call) ? .semibold : .bold))
                .foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if call.tafAbout != nil || call.tafReason != nil {
                // The taf's own words, possibly a customer's: in their own box, drawn plain and
                // apart from KIFF's, never in place of KIFF's amount, rule or action.
                VStack(alignment: .leading, spacing: 4) {
                    Text(words.line("needs_you.taf_says")).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
                    if let about = call.tafAbout { Text(verbatim: about).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                    if let reason = call.tafReason { Text(verbatim: reason).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true) }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.soft.opacity(0.08)))
                .accessibilityElement(children: .combine)
            }
            if !call.argumentLines.isEmpty { details(call) }
            // Why KIFF held it, in its own amber band right above the answers (the design book's page 3): KIFF's words,
            // else its outcome in the shared words (`reasonLine`).
            if let reason = call.reasonCard(words) {
                Text(verbatim: reason).font(.system(size: 14, weight: .medium)).foregroundColor(Theme.amberText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.amber.opacity(0.14)))
                    .accessibilityIdentifier("held.reason")
            }
    }

    /// Whether the card leads with money: KIFF's amount, that KIFF couldn't read it, or the old figure. Without one, the
    /// summary leads.
    static func leadsWithMoney(_ call: HeldCall) -> Bool {
        if let moves = call.moves, moves.read, moves.text != nil { return true }
        if call.moves?.read == false { return true }
        return call.amount != nil
    }

    /// A held purchase, as the approved design draws it (Thune): the shop, the total with what it includes, where it's
    /// delivered, the lines behind Show more (closed each time), the price rule and what the card allows beside the
    /// answers, and why the Card asks, every word KIFF's. Approving signs exactly these lines, open or closed.
    @ViewBuilder private func purchaseBody(_ call: HeldCall, _ p: Purchase) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: p.words.title).font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let subtitle = p.words.subtitle { Text(verbatim: subtitle).font(.system(size: 13)).foregroundColor(Theme.soft) }
        }
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: p.words.total).font(.system(size: 34, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                .accessibilityIdentifier("purchase.total")
            if let note = p.words.totalNote { Text(verbatim: note).font(.system(size: 12)).foregroundColor(Theme.dim) }
        }
        Text(verbatim: p.words.delivery).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
        // Who sells and who buys, the Card it's under, and what the statement will show: KIFF's words, always in view.
        ForEach([p.words.boughtFor, p.words.card, p.words.statement].compactMap { $0 }, id: \.self) { line in
            Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
        }
        purchaseLines(call, p)
        VStack(alignment: .leading, spacing: 4) {
            ForEach([p.words.priceRule, p.words.grant, p.words.buysNow].compactMap { $0 }, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(Theme.dim.opacity(0.6)).frame(width: 5, height: 5).accessibilityHidden(true)
                    Text(verbatim: fact).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if let reason = p.words.reason ?? call.reasonCard(words) {
            Text(verbatim: reason).font(.system(size: 12, weight: .medium)).foregroundColor(Theme.amberText)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(Capsule().fill(Theme.amber.opacity(0.14)))
        }
    }

    /// Show more and the lines it opens, each as the checkout lists it, then the charges, so the open list adds up to the total.
    @ViewBuilder private func purchaseLines(_ call: HeldCall, _ p: Purchase) -> some View {
        let open = purchaseOpen.contains(call.id) != linesOpenAtStart.contains(call.id)
        if !p.words.lines.isEmpty || !p.words.charges.isEmpty {
            Button {
                if open { purchaseOpen.remove(call.id) } else { purchaseOpen.insert(call.id) }
            } label: {
                HStack(spacing: 4) {
                    // KIFF's word for it; the chevron says whether it's open (no shared "Show less" word yet).
                    Text(verbatim: p.words.showMore ?? words.line("common.show_the_list"))
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).accessibilityHidden(true)
                }
                .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("purchase.show_more")
        }
        if open {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(p.words.lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: line.name).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                        Spacer(minLength: 8)
                        Text(verbatim: [line.quantity, line.amount].compactMap { $0 }.joined(separator: " · ")).font(.system(size: 13)).foregroundColor(Theme.soft)
                    }
                }
                ForEach(Array(p.words.charges.enumerated()), id: \.offset) { _, charge in
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: charge.name).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                        Spacer(minLength: 8)
                        Text(verbatim: charge.amount).font(.system(size: 13)).foregroundColor(Theme.soft)
                    }
                }
            }
            .padding(.top, 4)
            .overlay(Rectangle().fill(Theme.line).frame(height: 1), alignment: .top)
        }
    }

    /// The card's answers, as the iPad's `answers(refuseOnly:)`: what's sent, Approve once on the key, the over-total
    /// line, the next steps, then Refuse, and why the last answer wasn't taken.
    @ViewBuilder private func answers(_ call: HeldCall) -> some View {
        Text(verbatim: call.purchase?.words.nothingUntil ?? words.line("needs_you.nothing_sent")).font(.system(size: 14)).foregroundColor(Theme.soft)
        if call.partlyRead || model.unnamed(call) {
            // Something the owner must see didn't read (its taf's name among it): it can only be refused, here and on every app, so the card says
            // that, never to approve it elsewhere.
            Text(words.line("needs_you.held_unreadable")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("needs_you.held_unreadable")
        } else if model.route == .phoneOrPasskey, model.offersAsk(call) || model.phoneAsks[call.id] != nil {
            phoneAsk(call)
        } else if model.route == .phoneOrPasskey {
            Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
        } else if call.isInstall {
            // A held install: the version goes live from its card, then Coach hears (as the phones say it).
            Text(words.line("needs_you.install_from_card")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("needs_you.install_from_card")
        } else if call.fillsInChrome || call.purchaseUnreadable {
            // A fill in Chrome opens only with the phone's release: Refuse stays here, and allowing is the phone's.
            Text(words.line("approval.security_key.on_phone")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("needs_you.fill_on_phone")
        }
        let refusable = Self.refusable(call)
        if model.offersApproveOnce(call) {
            // Approve and Refuse side by side, one answer each, as the phones draw them; Refuse moves up beside it.
            HStack(alignment: .top, spacing: 10) {
                approveOnceButton(call)
                if refusable { refuseButton(call) }
            }
            .accessibilityIdentifier("needs_you.answer_row")
        }
        if !call.canApproveOnce, call.purchase == nil, !call.partlyRead, model.named(call) { overTotal }
        if model.offersExtraRoom(call, managesCards: managesCards) { extraRoomButton(call) }
        if call.purchase == nil, !call.purchaseUnreadable, model.named(call), let taf = tafs.first(where: { $0.kiffAgent == call.subject })?.tafID,
           model.offersAllow(call, taf: taf, managesCards: managesCards, allowIsLive: allowIsLive) {
            // The third answer, as the iPad's: a Card change, made on the tap, so calls like this go on their own.
            Button(words.line("needs_you.allow_from_now_on")) { model.openAllow(call, taf: taf) }
                .buttonStyle(OutlineButtonStyle())
                .disabled(model.answering != nil)
                .accessibilityIdentifier("needs_you.allow")
        }
        nextSteps(call)
        // Where Approve isn't offered here, Refuse stands alone, last, as before.
        if refusable, !model.offersApproveOnce(call), !askInRow(call) { refuseButton(call) }
        if let line = Self.notTakenLine(model, call) {
            Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.no)
        }
    }

    /// Refuse, as the iPad's outlined button, in red. Not for a purchase whose case can't be read: there's nothing to sign it for.
    private func refuseButton(_ call: HeldCall) -> some View {
        Button { Task { await model.refuse(call) } } label: {
            HStack(spacing: 8) {
                Text(words.line("needs_you.refuse"))
                if model.answering == call.id { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(OutlineButtonStyle(color: Theme.no))
        .disabled(model.answering != nil)
        .accessibilityIdentifier("needs_you.refuse")
    }

    /// Extra room, as the iPad's filled button under the over-total line, on the security key: KIFF's `change-card` for
    /// this one call, until that total resets. Its PIN sheet names the call.
    private func extraRoomButton(_ call: HeldCall) -> some View {
        Button { Task { await model.extraRoom(call) } } label: {
            HStack(spacing: 8) {
                Image(systemName: "key.fill").accessibilityHidden(true)
                Text(words.line("needs_you.extra_room"))
                if model.answering == call.id { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(model.answering != nil)
        .accessibilityIdentifier("needs_you.extra_room")
    }

    /// Over a total the Card keeps across calls, as the iPad's: approving once can't pass it (kiff/tafs#138, item 49).
    /// Someone who manages the Cards can give it extra room; anyone else is told who can.
    private var overTotal: some View {
        Text(words.line(managesCards ? "needs_you.over_total_manager" : "needs_you.over_total")).font(.system(size: 13)).foregroundColor(Theme.soft)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The call's next steps, as the iPad's: each refuses the call with that step for the taf, in its own words, signed
    /// by the device key once the person confirms, as Refuse is.
    @ViewBuilder private func nextSteps(_ call: HeldCall) -> some View {
        if !call.nextSteps.isEmpty {
            HStack(spacing: 8) {
                ForEach(call.nextSteps, id: \.self) { step in
                    Button { Task { await model.refuse(call, nextStep: step) } } label: { Text(verbatim: step).lineLimit(2) }
                        .buttonStyle(OutlineButtonStyle())
                        .disabled(model.answering != nil)
                }
            }
            .accessibilityIdentifier("needs_you.next_steps")
        }
    }

    /// Approve once on a Mac that can't sign, asked of the phone (M1-M3): while the ask waits, the phone's name, the time
    /// left and Cancel; once it's over, its outcome in one line, and Ask again where the design offers it. The time left
    /// is drawn from KIFF's end each second, not from the last read.
    /// KIFF's name for the phone an ask went to: the ask's, else the one a refusal named.
    private static func phoneName(_ ask: PhoneAsk.State?) -> String? {
        if let name = ask?.asked?.phoneName { return name }
        return ask?.phoneName
    }

    /// The button's words: Approve once with no ask or a cancelled one, Check again where its end couldn't be read, else
    /// Ask again (`HeldAsk.buttonKey`, as every screen).
    private static func askKey(_ ask: PhoneAsk.State?) -> String {
        HeldAsk.buttonKey(ask?.shown) ?? "needs_you.approve_once"
    }

    /// Whether a call can be refused here: one whose purchase can't be read only where it's bound to its case.
    static func refusable(_ call: HeldCall) -> Bool { !call.purchaseUnreadable || call.purchaseBinding != nil }

    /// Whether Refuse stands in the phone's ask's row: the card asks the phone (`answers`' branch) and no ask is under way, so
    /// Approve once is the button and not the panel. Then it isn't drawn again last.
    private func askInRow(_ call: HeldCall) -> Bool {
        guard model.route == .phoneOrPasskey, !call.partlyRead, !model.unnamed(call), model.offersAsk(call) else { return false }
        guard let ask = model.phoneAsks[call.id] else { return true }
        return ask.shown == .cancelled
    }

    @ViewBuilder private func phoneAsk(_ call: HeldCall) -> some View {
        let ask: PhoneAsk.State? = model.phoneAsks[call.id]
        // Typed and split out so macOS 12's Swift 5.7 type-checks this view in time.
        let askKey: String = Self.askKey(ask)
        if let ask, ask.shown != .cancelled {
            // After the ask, the card on a computer's one panel in the button's place (design/card-on-a-computer).
            TimelineView(.periodic(from: Date(), by: 1)) { context in
                PhoneAskPanel(shown: ask.shown(at: context.date), named: Self.phoneName(ask), what: words("needs_you.approve_once"),
                              again: model.offersAsk(call) ? { await model.askPhone(call) } : nil,
                              cancel: { await model.cancelAsk(call) }, busy: model.answering != nil, id: "needs_you")
            }
            .accessibilityIdentifier("needs_you.phone_ask")
        } else if model.offersAsk(call) {
            // Before it, Approve once, which asks the phone, with Refuse beside it in one row, as where the key approves; the phone
            // shows only in the panel, once asked.
            HStack(alignment: .top, spacing: 10) {
                Button { Task { await model.askPhone(call) } } label: {
                    HStack(spacing: 8) {
                        Text(words.line(askKey))
                        if model.answering == call.id { ProgressView().controlSize(.small) }
                    }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.answering != nil)
                .accessibilityIdentifier("needs_you.ask_phone")
                if Self.refusable(call) { refuseButton(call) }
            }
            .accessibilityIdentifier("needs_you.ask_row")
        }
    }

    /// Approve once, as the iPad's filled button above Refuse, on the security key: its PIN sheet names the call.
    private func approveOnceButton(_ call: HeldCall) -> some View {
        Button { Task { await model.approveOnce(call) } } label: {
            HStack(spacing: 8) {
                Image(systemName: "key.fill").accessibilityHidden(true)
                Text(words.line("needs_you.approve_once"))
                if model.answering == call.id { ProgressView().controlSize(.small) }
            }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(model.answering != nil)
        .accessibilityIdentifier("needs_you.approve_once")
    }

    private func countdown(_ expires: Date, at date: Date) -> some View {
        Text(verbatim: Self.left(until: expires, at: date, words: words))
            .font(.system(size: 12, design: .monospaced)).foregroundColor(Theme.amberText)
    }

    /// The line under a call's answers when the last one wasn't taken, as it is: KIFF's refusal
    /// in "KIFF didn't take the answer" words, a prompt's in its own.
    @MainActor static func notTakenLine(_ model: NeedsYouModel, _ call: HeldCall) -> String? { model.notTaken[call.id] }

    /// "8:06 left", as a clock counts down: m:ss, or h:mm:ss past an hour; "expired" at the end.
    static func left(until expires: Date, at date: Date, words: Words) -> String {
        let seconds = Int(expires.timeIntervalSince(date))
        guard seconds >= 1 else { return words("needs_you.expired") }
        return words("needs_you.left", ["time": HeldAsk.clock(seconds)])
    }
}

/// Alerts offered on Needs you while they're off, as the iPad's `AlertsCard`: a call waiting for the person reaches this
/// Mac even with tafs closed. Only in a `PUSH=1` build (`AlertsModel.pushes`), for someone whose role may answer held
/// calls; gone once alerts are on.
struct AlertsCard: View {
    @Environment(\.words) private var words
    @ObservedObject var model: AlertsModel

    var body: some View {
        if !model.on, model.canAnswerHolds != false {
            VStack(alignment: .leading, spacing: 8) {
                Text(words.line("needs_you.know_moment_taf_needs_you")).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                Text(words.line("needs_you.get_alert_when_call_waits")).font(.system(size: 14)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                if let why = model.why {
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                }
                Button(words.line(model.turningOn ? "needs_you.turning_on" : "needs_you.turn_alerts")) { Task { await model.turnOn(words: words) } }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(model.turningOn)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
            .accessibilityIdentifier("needs-you.alerts-card")
        }
    }
}


/// A saved sign-in that needs the owner (browser batch 2, frames 2a and 2b), every word tafs cloud's: soon, edged in amber,
/// with Later; or stopped, edged in red, its run waiting before it starts, with Skip this run. Sign in again opens planque's
/// live view; Why? says how tafs knows.
/// An app a taf uses whose sign-in ended, on Needs you (`reconnects`): tafs cloud's title and line, and its Sign in again,
/// which opens that connection's own Sign in again in Connect apps (`SignInAgain`).
struct ReconnectCard: View {
    let reconnect: Reconnect
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: HeldArguments.visible(reconnect.title)).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: HeldArguments.visible(reconnect.line)).font(.system(size: 14)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
            Button(HeldArguments.visible(reconnect.signIn), action: open).buttonStyle(PrimaryButtonStyle()).fixedSize()
                .accessibilityIdentifier("needs-you.reconnect." + reconnect.id)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).stroke(Theme.amber.opacity(0.45)))
    }
}

/// "Your turn on {site}" on Needs you, as the iPhone's `YourTurnCard` and Android's `YourTurnPanel`: the taf's ask, or a held
/// send's line, when it's open until, then Open and Not now, every word tafs cloud's. One planque couldn't show has only its OK.
struct YourTurnCard: View {
    @ObservedObject var model: NeedsYouModel
    let turn: YourTurn

    var body: some View {
        let busy = model.answeringTurn != nil
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: turn.words.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let ask = turn.words.ask {
                Text(verbatim: ask).font(.system(size: 13)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            // A held send's line: what it is, and that nothing was sent yet.
            if let line = turn.words.line {
                Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true)
            }
            if let until = turn.words.until {
                Text(verbatim: until).font(.system(size: 12.5)).foregroundColor(Theme.amberText)
            }
            HStack(spacing: 10) {
                if turn.notShown, let ok = turn.words.ok {
                    Button { Task { await model.declineTurn(turn) } } label: { Text(verbatim: ok).padding(.horizontal, 16) }
                        .buttonStyle(OutlineButtonStyle()).fixedSize().disabled(busy || model.handDecline == nil)
                        .accessibilityIdentifier("needs-you.your-turn.ok")
                } else if let open = turn.words.open, let notNow = turn.words.notNow {
                    if model.handView != nil {
                        Button(open) { Task { await model.openTurn(turn) } }
                            .buttonStyle(PrimaryButtonStyle()).fixedSize().disabled(busy)
                            .accessibilityIdentifier("needs-you.your-turn.open")
                    }
                    Button { Task { await model.declineTurn(turn) } } label: { Text(verbatim: notNow).padding(.horizontal, 16) }
                        .buttonStyle(OutlineButtonStyle()).fixedSize().disabled(busy || model.handDecline == nil)
                        .accessibilityIdentifier("needs-you.your-turn.not-now")
                }
            }
            if let problem = model.signInProblem[NeedsYouModel.turnKey(turn)] {
                Text(verbatim: problem).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.amber.opacity(0.55)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("needs-you.your-turn")
    }
}

struct SignInNeedCard: View {
    @Environment(\.words) private var words
    @ObservedObject var model: NeedsYouModel
    let need: SignInNeed
    /// Reads Home again after Later or Skip this run.
    var reread: () async -> Void = {}
    @State private var whyShown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // tafs cloud's eyebrow above its title, as the frames draw it; an older tafs cloud sends none.
            if let eyebrow = need.words.eyebrow {
                Text(verbatim: Script.caps(eyebrow, language: words.language)).font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(need.stopped ? Theme.no : Theme.amberText)
            }
            Text(verbatim: need.words.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: need.words.line).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
            // A why with no label for its control (an older tafs cloud): its words under the line.
            if let why = need.words.why, need.words.whyTitle == nil {
                Text(verbatim: why).font(.system(size: 12.5)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            buttons
            if let problem = model.signInProblem[need.id] {
                Text(verbatim: problem).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous)
            .stroke(need.stopped ? Theme.no.opacity(0.35) : Theme.amber.opacity(0.55)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("needs-you.sign-in-need")
    }

    /// Sign in again, then Later or Skip this run beside it, then Why? when tafs cloud labels it, as the frames draw them.
    private var buttons: some View {
            HStack(spacing: 10) {
                if model.siteSignIn != nil {
                    Button(need.words.signIn) { Task { await model.signIn(need) } }
                        .buttonStyle(PrimaryButtonStyle()).fixedSize()
                        .accessibilityIdentifier("needs-you.sign-in")
                }
                Button { Task { await model.putOff(need, reread: reread) } } label: { Text(verbatim: need.words.other).padding(.horizontal, 16) }
                    .buttonStyle(OutlineButtonStyle()).fixedSize()
                    .accessibilityIdentifier(need.stopped ? "needs-you.sign-in.skip" : "needs-you.sign-in.later")
                if let why = need.words.why, let title = need.words.whyTitle {
                    Button { whyShown.toggle() } label: { Text(verbatim: title).padding(.horizontal, 16) }
                        .buttonStyle(OutlineButtonStyle()).fixedSize()
                        .accessibilityIdentifier("needs-you.sign-in.why")
                        .popover(isPresented: $whyShown) {
                            Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.ink)
                                .fixedSize(horizontal: false, vertical: true).frame(width: 300, alignment: .leading).padding(12)
                        }
                }
            }
    }
}
