import Combine
import Network
import SwiftUI

@MainActor
final class CoachModel: ObservableObject {
    /// Its own list of chats was asked for from outside the view (Needs you's line of setups not finished): the view opens it, once.
    @Published var chatsAsked = false

    /// Whether the list of chats was asked for, taken once. The view reads it as it appears too, not only when it changes: Needs
    /// you's button opens Coach's panel and asks for the list in the same moment, before the view is on screen to see a change,
    /// so the list never opened and the ask stayed (v0.1-35, seen on its signed build).
    func takeChatsAsked() -> Bool {
        guard chatsAsked else { return false }
        chatsAsked = false
        return true
    }
    enum State: Equatable {
        case loading
        /// Coach hasn't been started on this account.
        case notStarted
        case loaded(Coach, Thread.Page)
        case unread(why: String)
    }

    /// A message the person sent that the thread doesn't have yet, or that didn't go.
    struct Pending: Equatable {
        let text: String
        /// When the person first sent it.
        var at = Date()
        /// Why it didn't go, in tafs cloud's words when it sent some; nil while it is going.
        var failed: String?
        /// tafs cloud's id for it once taken: the thread's copy carries the same.
        var id: String?
        /// The files that went with it, shown with it until the thread has it.
        var files: [AttachmentRef] = []
    }

    /// The app's own id for the message in `pending` (`client_message_id`): the same on its stream, its plain send and
    /// its Retry, so tafs cloud takes it once. Apart from `Pending`, which tests compare whole.
    private var pendingMessageID: String?

    @Published private(set) var state: State = .loading {
        // A thread read, or a new conversation, puts right a reopen that failed, as the
        // iPad's `setupError = nil` on each read.
        didSet { notReopened = nil }
    }
    /// What the person is typing, not sent yet, for each conversation (`boxKey`), as the iPhone's `setupBoxes` and
    /// Android's, Linux's and Windows' boxes: another conversation opens with its own, and going back finds its words.
    /// Only Send or the person clears one; sign-out clears them all.
    @Published private(set) var boxes: [String: String] = [:]
    /// The box of the conversation shown.
    var draft: String {
        get { boxes[boxKey] ?? "" }
        set { boxes[boxKey] = newValue.isEmpty ? nil : newValue }
    }
    /// The conversation shown, as its box's key, as the iPhone's `setupBoxKey`: a chat by its session; a new one, while
    /// nothing went from it, by the taf it improves (`newKey`), so another taf's never opens with its words; a new one whose
    /// first message went, its own "sending:<n>" until tafs cloud names it; before any is chosen, "latest". A taf's own
    /// chat has one.
    var boxKey: String {
        guard isCoach else { return "live" }
        if let chat { return "chat:" + chat }
        if fresh { return freshSent == conversation ? "sending:\(conversation)" : newKey }
        return "latest"
    }
    /// A new conversation's box before anything went from it: one for each taf it improves, and one for a plain new one.
    private var newKey: String { "new:" + (improving?.id ?? "") }
    /// The new conversation whose first message went, by its number: its box is its own from then on.
    private var freshSent: Int?
    /// The new-conversation box each "sending:<n>" box came from, so words that come back go to that taf's new one.
    private var sendingFrom: [String: String] = [:]
    /// Where each box went when its conversation was named or moved, so words given back to a box taken at Send follow it.
    private var boxMoves: [String: String] = [:]
    /// A box's key now, after the moves since it was taken.
    private func currentBox(_ key: String) -> String {
        var key = key
        for _ in 0..<16 { guard let next = boxMoves[key] else { break }; key = next }
        return key
    }
    /// The box a message goes from, taken at Send, as the iPhone's `takeSetupBox`: a new conversation's first message gives
    /// it a box of its own, with its tray, so the next new one opens empty while this one's message is on its way.
    @discardableResult
    private func takeBox() -> String {
        if isCoach, fresh, freshSent != conversation {
            let sending = "sending:\(conversation)"
            sendingFrom[sending] = newKey
            mergeBox(from: newKey, into: sending)
            freshSent = conversation
        }
        return boxKey
    }
    /// The same conversation got its name, or tafs cloud moved it: its box and its tray go with it, after what the new key
    /// holds, and later give-backs to the old key follow. Opening another conversation never moves anything.
    private func moveBox(from old: String, to new: String) {
        guard old != new else { return }
        mergeBox(from: old, into: new)
        // What waits for the internet follows its conversation, after what waits there already.
        if let moved = waitingChats.removeValue(forKey: old) {
            if var there = waitingChats[new] {
                for m in moved.box.waiting { there.box.wait(m) }
                waitingChats[new] = there
            } else { waitingChats[new] = moved }
        }
        boxMoves[old] = new
    }
    /// Joins one box and tray into another, nothing dropped: the words first written come first.
    private func mergeBox(from old: String, into new: String) {
        guard old != new else { return }
        if let words = boxes[old] {
            boxes[new] = [words, boxes[new]].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
            boxes[old] = nil
        }
        if let tray = trays[old] {
            var joined = trays[new] ?? ChatFiles()
            joined.putBack(tray.files)
            trays[new] = joined
            trays[old] = nil
        }
    }
    /// Words that didn't go, back in the box they were written in (`box`, taken at Send), never the one shown if it's
    /// another conversation's: before what's there, since they were written first. A new conversation left with its first
    /// message not taken can't be opened again: its words go to the new-conversation box of the same taf.
    private func giveBack(_ words: String, to box: String) {
        guard !words.isEmpty else { return }
        var target = currentBox(box)
        if target.hasPrefix("sending:"), target != boxKey { target = returnSending(target) }
        boxes[target] = [words, boxes[target]].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    /// A "sending:<n>" box whose conversation was left with nothing on its way and nothing named: back to the new box of
    /// the taf it was for.
    @discardableResult
    private func returnSending(_ key: String) -> String {
        let back = sendingFrom[key] ?? "new:"
        moveBox(from: key, to: back)
        sendingFrom[key] = nil
        return back
    }
    /// Leaving a conversation: a message that didn't go (not sent, or waiting on the AI consent) goes back to its box, since
    /// its row goes. The first box of all, before any chat, goes to the next new conversation's. A new one whose first
    /// message went, with nothing on its way any more, gives its box back to its taf's new one, since nothing would name it.
    private func leaving() {
        // Another chat opened, or this one again: each card's minute starts anew.
        unreadSince = [:]
        if let left = pending, left.failed != nil || consent != nil { giveBack(left.text, to: boxKey) }
        guard isCoach else { return }
        if chat == nil, !fresh { moveBox(from: "latest", to: "new:"); return }
        let onItsWay = pending != nil && pending?.failed == nil && consent == nil
        if fresh, freshSent == conversation, !onItsWay { returnSending(boxKey) }
    }
    /// A new conversation left with its first message on its way, which tafs cloud took: its box goes to the chat named.
    private func nameLeft(_ started: Int, _ session: String?) {
        guard let session, !session.isEmpty else { return }
        moveBox(from: currentBox("sending:\(started)"), to: "chat:" + session)
    }
    /// Whether a new conversation left while its first message went keeps a box apart, still to be named.
    private func leftUnnamed(_ started: Int) -> Bool {
        let box = currentBox("sending:\(started)")
        return box.hasPrefix("sending:") && (boxes[box] != nil || trays[box] != nil)
    }
    /// Files a message didn't take, back in the tray of the conversation they were picked in.
    private func putBack(_ taken: [PendingFile], to tray: String) {
        guard !taken.isEmpty else { return }
        var files = trays[tray] ?? ChatFiles()
        files.putBack(taken)
        trays[tray] = files
    }
    /// tafs cloud's words for a message refused for want of a plan (`PlanPrompt`): drawn as a prompt above the box, with
    /// Solo's line, Choose a plan and Not now, until the person chooses, sends again or starts a new conversation.
    @Published private(set) var planNeeded: String?
    @Published private(set) var pending: Pending?
    /// The card whose answer is on its way, by its key, and why an answer didn't go.
    @Published private(set) var answering: String?
    @Published private(set) var notAnswered: [String: String] = [:]
    /// The AI-data consent to ask for before the message can go.
    @Published private(set) var consent: TafsCloud.AIConsent?
    /// The answer as it is written, while a run streams.
    @Published private(set) var live: LiveAnswer?
    /// tafs cloud's words for why the last run stopped, when it stopped with a reason for the person.
    @Published private(set) var stopped: String?
    /// What was written with no internet, by the box it was written from (`boxKey`), as Windows' chat boxes: it waits there,
    /// shown in its chat, and goes by itself once the internet is back, on screen or not. Kept while the app runs alone.
    @Published private(set) var waitingChats: [String: WaitingChat] = [:] {
        // What waits here, for the questions asked before it's lost (`WaitingAnywhere`).
        didSet { WaitingAnywhere.shared.set(self, count: waitingChats.values.reduce(0) { $0 + $1.box.waiting.count }) }
    }
    /// The conversation shown's messages that wait for the internet.
    var waitingHere: [WaitingMessage] { waitingChats[boxKey]?.box.waiting ?? [] }
    /// What a waiting message here says, and whether it offers Don't send (`WaitingShown`).
    func waitingShown(_ id: String) -> WaitingShown {
        waitingChats[boxKey]?.box.shown(id) ?? WaitingShown(label: "chat.queued.waiting", dontSend: true)
    }
    /// The internet's coming back, watched once (`load`).
    private var internetWatch: AnyCancellable?
    /// One sender at a time.
    private var sendingWaiting = false
    /// Coach's chat shown, by its session: the newest when Coach opens, as the iPad's `setupChat`.
    @Published private(set) var chat: String?
    /// A new conversation before its first message, as the iPad's `setupFresh`: nothing is read
    /// for it, and its first message asks tafs cloud for a new chat.
    @Published private(set) var fresh = false
    /// Moves on with each new conversation: what comes back for the one before is dropped.
    private var conversation = 0
    /// The taf a new conversation improves, as the iPad's `setupImproving`: its first message
    /// goes to tafs cloud's improve route, which puts the taf in front of it. Nil otherwise.
    @Published private(set) var improving: Improving?
    /// The files picked for the next message, as they go up, as the iPad's `chatFiles[key]`
    /// (AppModel.swift:4727): sent with the message, and taken from here once it goes.
    /// Each conversation's tray, by the same key as its box.
    @Published private(set) var trays: [String: ChatFiles] = [:]
    /// The tray of the conversation shown.
    private(set) var files: ChatFiles {
        get { trays[boxKey] ?? ChatFiles() }
        set { trays[boxKey] = newValue.isEmpty ? nil : newValue }
    }
    /// Why a file wasn't added, or a message with files didn't go, as the iPad's `fileNotices[key]`.
    @Published private(set) var fileNotice: String?
    /// Why a message written while the taf worked wasn't kept (tafs cloud's words, as `held_full` sends them, or why it
    /// failed): the words go back in the box to send later. Never a "Not sent" row.
    @Published private(set) var steerNotice: String?
    /// The words last steered and their `client_message_id`, kept until tafs cloud answers, for a try again.
    private var steerTry: (text: String, id: String)?
    /// Where files' bytes go and come from.
    private let store: FileStore

    struct Improving: Equatable {
        /// The taf's id in tafs cloud.
        let id: String
        let name: String
    }
    private let cloud: CloudClient
    /// Opens the answer's stream; nil sends plainly and reads the thread again instead.
    private let streamer: LineStream?
    /// A version's trial chat (`Trials`): its thread and messages are the trial's own routes, text only, never streamed.
    var trial = false
    private let sleep: (TimeInterval) async throws -> Void
    private let now: () -> Date
    private var following = 0
    /// Whether a follow is under way (`follow`): a read that finds a run at work starts one only when none is.
    private var followingNow = false
    /// Whether a read that finds a run at work follows it (`followUnfollowed`). On; a test of something else turns it off,
    /// so its canned answers go to what it tests.
    var followsRunsAtWork = true
    /// The answer streaming now, as the iPad's `setupStream`: a new conversation cancels it.
    private var streaming: Task<Void, Never>?

    /// While an answer is owed, the thread is read again soon at first, then less and less often, with jitter, and
    /// stops after `followAtMost` reads (`Backoff.answer`, tafs docs/scale.md): a slow fallback, never a fixed loop.
    static let followAtMost = Backoff.answer.reads

    /// The taf whose chat this is, when it isn't Coach's: then nothing is read to find it.
    private let fixed: Coach?
    /// This device's planque proof for Coach's thread read, as the iPad's `loadSetupThread`: signed
    /// with the device key and no prompt, so tafs cloud marks Coach's approval and sign-in cards
    /// (`wider`). Nil, or nil from it, reads the thread unmarked; a taf's chat never sends it.
    private let proof: (() async -> String?)?

    /// `grants` reads planque's grants and `drafts` one of KIFF's drafts, for what Coach's cards
    /// name. Left out, Coach's own chat in the signed-in window (the one given a `proof`) reads them
    /// as the iPad does: planque's grants with this device's proof (`ConnectionsSource`, the read
    /// Connect apps sends), and a draft with the session (`AccountClient.draft(id:)`). Nothing else
    /// reads them.
    init(cloud: CloudClient, taf: Coach? = nil, streamer: LineStream? = nil, sleep: @escaping (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) },
         now: @escaping () -> Date = Date.init, store: FileStore = URLSessionFileStore(), proof: (() async -> String?)? = nil,
         grants: (() async throws -> [AppConnections.Grant])? = nil, drafts: ((String) async throws -> AccountClient.Draft)? = nil,
         profileWords: ((JCS.Value) async throws -> ProfileWords)? = nil,
         previews: ((String, [String: String]) async throws -> AccountClient.Draft)? = nil,
         reaskPreviews: ((String, AppConnections.Grant.SetupReadsAsk) async throws -> AccountClient.Draft)? = nil) {
        self.cloud = cloud
        self.fixed = taf
        self.proof = proof
        self.streamer = streamer
        self.sleep = sleep
        self.now = now
        self.store = store
        if taf == nil, let proof {
            let planque: () async throws -> [AppConnections.Grant] = {
                try await ConnectionsSource(transport: NetworkTransport(base: URL(string: PlanqueClient.baseURL)!), tenant: cloud.session.tenant,
                                            language: cloud.language, proof: proof, sha256: PasskeyCrypto.sha256).grants()
            }
            let kiff: (String) async throws -> AccountClient.Draft = { id in
                try await AccountClient(transport: NetworkTransport(), session: cloud.session, language: cloud.language).draft(id: id)
            }
            let words: (JCS.Value) async throws -> ProfileWords = { profile in
                try await AccountClient(transport: NetworkTransport(), session: cloud.session, language: cloud.language)
                    .profileWords(for: profile, sha256: PasskeyCrypto.sha256)
            }
            let preview: (String, [String: String]) async throws -> AccountClient.Draft = { id, kinds in
                try await AccountClient(transport: NetworkTransport(), session: cloud.session, language: cloud.language).draft(id: id, kinds: kinds)
            }
            let reask: (String, AppConnections.Grant.SetupReadsAsk) async throws -> AccountClient.Draft = { grant, ask in
                try await AccountClient(transport: NetworkTransport(), session: cloud.session, language: cloud.language).setupReadsPreview(grant: grant, ask: ask)
            }
            self.readGrants = grants ?? planque
            self.readDraft = drafts ?? kiff
            self.readProfileWords = profileWords ?? words
            self.readPreview = previews ?? preview
            self.readReask = reaskPreviews ?? reask
        } else {
            self.readGrants = taf == nil ? grants : nil
            self.readDraft = taf == nil ? drafts : nil
            self.readProfileWords = taf == nil ? profileWords : nil
            self.readPreview = taf == nil ? previews : nil
            self.readReask = taf == nil ? reaskPreviews : nil
        }
    }

    // MARK: What Coach's cards name: planque's grants, KIFF's drafts, Coach's tools

    /// planque's grants, as the iPad's `grants`: a hand-over's tools by their approval's title
    /// (`AppConnections.toolTitle`), an approval's connection line, and the tools "Taking shape"
    /// lists. Kept in memory only, and gone at sign-out.
    @Published private(set) var grants: [AppConnections.Grant] = []
    /// KIFF's drafts the approvals name, by id, as the iPad's `setupDrafts` and `setupDraftErrors`:
    /// read, or why not. Kept in memory only, and gone at sign-out.
    @Published private(set) var drafts: [String: DraftRead] = [:]
    enum DraftRead: Equatable {
        case read(AccountClient.Draft)
        case failed(String)
        var draft: AccountClient.Draft? { if case .read(let draft) = self { return draft } else { return nil } }
    }
    /// Coach's tools as `GET /v1/setup` says them (`tools`), as the iPad's `coachTools`; nil from a
    /// tafs cloud that sends none.
    @Published private(set) var coachTools: CoachTools?
    /// tafs cloud's talks-first start, while there's no Coach: Coach's agent alone, which a Mac whose session isn't
    /// view-only starts with its device key (`CoachStart.startTalksFirst`, `CoachStart.mayTalkFirst`). Kept only when it's exactly that (`talksFirstStartable`); nil otherwise.
    @Published private(set) var talksFirst: CoachStart.FirstStart?
    /// tafs cloud's first start as a pair whose batch KIFF takes as an ask (`Ask.coachTools`): what a Mac that can't approve
    /// asks its phone for. Nil otherwise.
    @Published private(set) var toolsAsk: CoachStart.FirstStart?
    /// This Mac's ask of its phone for Coach's start, and where it stands, as a held call's card shows one (`HeldAsk`).
    @Published private(set) var startAsk: PhoneAsk.State?
    @Published private(set) var askingPhone = false
    /// The ask for Coach's tools step once Coach exists (3.1), as Windows' and Linux's: its state, and while it's sent.
    @Published private(set) var toolsPhoneAsk: PhoneAsk.State?
    @Published private(set) var askingPhoneTools = false
    /// An approval card's approve asked of the phone (3.1), by card: a connection's (planque's grant), or the taf's own Card
    /// (`approveCardOnPhone`). The ask as last read.
    @Published private(set) var grantPhoneAsks: [String: PhoneAsk.State] = [:]
    /// The card whose ask is being sent.
    @Published private(set) var askingPhoneGrant: String?
    /// The one ask of the phone each of these screens waits on (`PhoneAsk`): Coach's start, its tools step, and each card's.
    private var startAsker: PhoneAsk?
    private var toolsAsker: PhoneAsk?
    private var cardAskers: [String: PhoneAsk] = [:]
    private let readGrants: (() async throws -> [AppConnections.Grant])?
    private let readDraft: ((String) async throws -> AccountClient.Draft)?
    private let readPreview: ((String, [String: String]) async throws -> AccountClient.Draft)?
    private let readReask: ((String, AppConnections.Grant.SetupReadsAsk) async throws -> AccountClient.Draft)?

    // MARK: planque's re-ask of Setup's reads, drawn here and approved on the phone or the iPad

    /// Setup's read Card for each grant's re-ask, as KIFF previews it (`AccountClient.setupReadsPreview`), by grant: read,
    /// or why not. Only drawn: this Mac signs nothing at planque, so its Approve is the phone's or the iPad's. Kept in
    /// memory only, and gone at sign-out.
    @Published private(set) var reaskDrafts: [String: DraftRead] = [:]

    // MARK: The person's kinds on the setup approval, as the iPhone's `AppModel.kindPicks`

    /// The kinds the person picked ("It only reads"), by the draft's version, then action. Kept only for that version: a
    /// changed Card asks again. Signed only with the Card's confirm. Gone at sign-out.
    @Published private(set) var kindPicks: [String: [String: ToolKind]] = [:]
    /// KIFF's preview of the draft with those picks: its "You said…" lines are what the card draws, and its Cards'
    /// `kinds_said` what the confirm is held to.
    @Published private(set) var kindPreviews: [String: AccountClient.Draft] = [:]
    /// Why a pick couldn't be shown with KIFF's lines: the pick is dropped, never signed unshown.
    @Published private(set) var kindPickWhy: [String: String] = [:]
    static func kindPicksKey(_ id: String, version: String) -> String { id + "@" + version }

    /// The person's picks on `draft`: only those KIFF serves for their grants (`ToolKinds.servedPicks`) are kept, then
    /// KIFF's preview of the draft with them is read. No picks: the draft as it is.
    func pickKinds(_ asked: [String: ToolKind], draft: AccountClient.Draft) {
        let picks = ToolKinds.servedPicks(asked, in: draft)
        let id = draft.id, version = draft.version
        let key = Self.kindPicksKey(id, version: version)
        kindPicks[key] = picks.isEmpty ? nil : picks
        kindPickWhy[key] = nil
        kindPreviews[key] = nil
        guard !picks.isEmpty else { return }
        let gen = accountGeneration
        Task { await previewKinds(id: id, version: version, picks: picks, gen: gen) }
    }

    func previewKinds(id: String, version: String, picks: [String: ToolKind], gen: Int) async {
        let key = Self.kindPicksKey(id, version: version)
        guard let readPreview else { return }
        do {
            let shown = try await readPreview(id, picks.mapValues(\.rawValue))
            // Signed out, or picked again meanwhile: this answer is for nothing on screen.
            guard gen == accountGeneration, kindPicks[key] == picks else { return }
            // KIFF answered another version: the Card changed, so the pick is asked again.
            guard shown.version == version else { kindPicks[key] = nil; return }
            kindPreviews[key] = shown
        } catch {
            guard gen == accountGeneration, kindPicks[key] == picks else { return }
            kindPicks[key] = nil
            kindPickWhy[key] = Self.why(error)
        }
    }

    /// What the confirm of this draft's version sends of the person's kinds: each pick KIFF still serves in `drawn`, the
    /// draft as read now (`ToolKinds.servedPicks`), and each previewed Card's `kinds_said`. Nil with no picks, so the
    /// confirm is the one it always was.
    func kindsToSign(_ id: String, version: String, drawn: AccountClient.Draft?) -> KindPicks? {
        let key = Self.kindPicksKey(id, version: version)
        guard let stored = kindPicks[key] else { return nil }
        let picks = ToolKinds.servedPicks(stored, in: drawn)
        guard !picks.isEmpty else { return nil }
        var said: [String: String] = [:]
        for card in kindPreviews[key]?.cards ?? [] { if let id = card.id, let digest = card.kindsSaid { said[id] = digest } }
        return KindPicks(kinds: picks.mapValues(\.rawValue), kindsSaid: said)
    }

    /// Whether the draft read now (`drawn`) no longer serves every pick kept for this version: then the picks and their
    /// preview are dropped, so the owner picks again over what's served, and the confirm signs nothing meanwhile.
    func dropsUnservedPicks(_ id: String, version: String, drawn: AccountClient.Draft?) -> Bool {
        let key = Self.kindPicksKey(id, version: version)
        guard let stored = kindPicks[key], ToolKinds.servedPicks(stored, in: drawn) != stored else { return false }
        kindPicks[key] = nil
        kindPreviews[key] = nil
        return true
    }

    /// A pick whose KIFF preview hasn't come: the card's confirm waits, signed by nothing (as the iPhone's and Android's).
    func kindsWaiting(_ id: String, version: String) -> Bool {
        let key = Self.kindPicksKey(id, version: version)
        guard let picks = kindPicks[key], !picks.isEmpty else { return false }
        return kindPreviews[key] == nil
    }

    /// A confirm with picks that didn't go through: KIFF's lines may have moved since, so they're read again.
    func readKindsAgain(_ id: String, version: String) async {
        let key = Self.kindPicksKey(id, version: version)
        guard let picks = kindPicks[key], !picks.isEmpty else { return }
        kindPreviews[key] = nil
        await previewKinds(id: id, version: version, picks: picks, gen: accountGeneration)
    }
    private let readProfileWords: ((JCS.Value) async throws -> ProfileWords)?

    /// KIFF's words for each waiting approval's connection profile, by grant id, as the iPad's `profileWords` and
    /// `profileWordsError`: read, or the line saying why not. Shown only for exactly the profile in the grant read
    /// now (`shownWords`). Kept in memory only, and gone at sign-out.
    @Published private(set) var profileWords: [String: ProfileWordsRead] = [:]
    enum ProfileWordsRead: Equatable {
        case read(ProfileWords)
        /// The line's key, said in the words' place, and the digest of the profile it failed for: not read again
        /// for that same profile, as the iPad's, which reads once per digest.
        case failed(String, profile: String)
    }

    /// The words to show for `grant`: only KIFF's words for exactly its profile, as the iPad's `shownWords`.
    func shownWords(for grant: AppConnections.Grant) -> ProfileWords? {
        guard let profile = grant.profile, case .read(let words)? = profileWords[grant.id],
              (try? ProfileWords.digest(profile, sha256: PasskeyCrypto.sha256)) == words.profileSHA256 else { return nil }
        return words
    }

    /// Why KIFF's words for `grant` weren't read, as a line's key; none while they're read or being read.
    func profileWordsFailed(for grant: AppConnections.Grant) -> String? {
        if case .failed(let key, _)? = profileWords[grant.id] { return key }
        return nil
    }

    /// Reads KIFF's words for `grant`'s profile with the session, as the iPad's `loadProfileWords`: none for a grant
    /// without one, and not again while the words read are still that profile's. A read after sign-out is dropped.
    func readWords(for grant: AppConnections.Grant) async {
        guard let readProfileWords, let profile = grant.profile,
              let digest = try? ProfileWords.digest(profile, sha256: PasskeyCrypto.sha256) else { return }
        if shownWords(for: grant) != nil { return }
        // Failed for this very profile: not again on every refresh. A new profile (another digest) is read.
        if case .failed(_, let failedFor)? = profileWords[grant.id], failedFor == digest { return }
        let gen = accountGeneration
        do {
            let words = try await readProfileWords(profile)
            guard gen == accountGeneration else { return }
            profileWords[grant.id] = .read(words)
        } catch {
            guard gen == accountGeneration else { return }
            profileWords[grant.id] = .failed((error as? ProfileWords.Failure)?.key ?? ProfileWords.Failure.notWords.key, profile: digest)
        }
    }

    /// planque is read for Coach's cards with this Mac's proof, as Windows gates "Taking shape" on
    /// planque being there to read tools. It stands for the iPad's `planqueReady`, which this Mac is
    /// only after a Start made on it.
    var readsPlanque: Bool { readGrants != nil }

    /// The drafts read, by id.
    var readDrafts: [String: AccountClient.Draft] { drafts.compactMapValues(\.draft) }

    /// What the chat's cards name that's read from elsewhere, and where each stands: when it
    /// changes, `readNamed` reads again. Empty when nothing is named.
    var named: String {
        guard isCoach, case .loaded(_, let page) = state else { return "" }
        var parts: [String] = []
        for card in page.cards {
            // With the card's own word that its connection is made: approved on the phone, planque is read again here.
            if let grant = card.grant { parts.append("g:\(grant):\(card.answerState ?? "-"):\(card.connected ? "c" : "-")") }
            if card.type == "approval", let draft = card.draft { parts.append("d:\(draft):\(card.answerState ?? "-")") }
            if card.isHandOver, !card.tools.isEmpty { parts.append("t:\(card.key)") }
        }
        return parts.joined(separator: "|")
    }

    /// Reads what the chat's cards name, as the iPad's `refreshConnections` and `readCardDraft`:
    /// planque's grants when a card names one or a hand-over lists tools; each draft an approval
    /// names. Reads only. A read that fails keeps what was read; one after sign-out is dropped.
    func readNamed() async {
        guard isCoach, case .loaded(_, let page) = state else { return }
        let gen = accountGeneration
        if let readGrants, page.cards.contains(where: { $0.grant != nil || ($0.isHandOver && !$0.tools.isEmpty) }),
           let read = try? await readGrants(), gen == accountGeneration {
            grants = read
        }
        var ids: [String] = []
        for card in page.cards where card.type == "approval" {
            if let id = card.draft, !ids.contains(id) { ids.append(id) }
        }
        for id in ids { await read(draft: id) }
        // KIFF's words for each waiting approval's connection, for the card to show under planque's.
        for card in page.cards where card.type == "approval" && card.answerState == nil {
            if let grant = grant(for: card), grant.profile != nil { await readWords(for: grant) }
        }
    }

    /// Reads one of KIFF's drafts again, as the iPad's `readCardDraft`: Try again on a card whose
    /// Card couldn't be read.
    func read(draft id: String) async {
        guard let readDraft else { return }
        let gen = accountGeneration
        do {
            let draft = try await readDraft(id)
            guard gen == accountGeneration else { return }
            drafts[id] = .read(draft)
        } catch {
            guard gen == accountGeneration else { return }
            // A draft read once stays drawn: only one never read says why.
            if drafts[id]?.draft == nil { drafts[id] = .failed(Self.why(error)) }
        }
    }

    /// The re-ask an approval card shows: on a card with no draft, its connection's re-ask, if planque holds one, as the
    /// iPhone's `reask(for:)`.
    func reask(for card: Thread.Card) -> AppConnections.Grant.SetupReadsAsk? {
        guard card.type == "approval", card.draft == nil else { return nil }
        return grant(for: card)?.reask
    }

    /// The re-ask's read Card, if KIFF's preview is read at the re-ask's digest: another digest is another re-ask.
    func reaskDraft(for card: Thread.Card) -> AccountClient.Draft? {
        guard let ask = reask(for: card), let id = card.grant, let draft = reaskDrafts[id]?.draft, draft.version == ask.digest else { return nil }
        return draft
    }

    /// Reads KIFF's preview of the re-ask's read Card for `grant`, once per digest: a read with the session, never signed.
    func loadReask(_ grant: AppConnections.Grant) async {
        guard let readReask, let ask = grant.reask else { return }
        if reaskDrafts[grant.id]?.draft?.version == ask.digest { return }
        let gen = accountGeneration
        do {
            let draft = try await readReask(grant.id, ask)
            guard gen == accountGeneration else { return }
            reaskDrafts[grant.id] = .read(draft)
        } catch {
            guard gen == accountGeneration else { return }
            reaskDrafts[grant.id] = .failed(Self.why(error))
        }
    }

    /// What this Mac has read of what a card asks (`ApprovalLines.CardRead`): KIFF's draft for a card that names one, read or
    /// failed; else planque's grant, listed or not yet. A card that names neither, or a chat that reads neither (a taf's
    /// own), has nothing to wait for: it's read as it is.
    func cardRead(_ card: Thread.Card) -> ApprovalLines.CardRead {
        let read = readState(card)
        // Read: its minute is forgotten, so a card that's late again later starts a new one, never "couldn't read" at once.
        if read == .read { unreadSince[card.key] = nil }
        return read
    }

    private func readState(_ card: Thread.Card) -> ApprovalLines.CardRead {
        if let id = card.draft {
            guard readDraft != nil else { return .read }
            switch drafts[id] {
            case .read(let draft)? where draft.cards == nil:
                // A draft whose Cards weren't read is no draft read: being read, never "can't approve", as Windows'
                // `DraftUnread`.
                return .unread
            case .read?:
                // Its app's grant not listed yet, or tafs cloud's mark not come (`ApprovalLines.awaitsMark`): being read.
                let listed = readGrants == nil ? nil : grant(for: card)
                if readGrants != nil, card.grant.map({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) == true, listed == nil {
                    return .unread
                }
                return ApprovalLines.awaitsMark(card, connected: listed?.connected) ? .unread : .read
            case .failed?: return .failed
            case nil: return .unread
            }
        }
        if card.grant != nil, readGrants != nil { return grant(for: card) == nil ? .unread : .read }
        return .read
    }

    /// When this Mac first drew each card unread: its minute counts from there, never from the card's time in the thread.
    /// Kept in memory only.
    private var unreadSince: [String: Date] = [:]

    /// When this Mac first drew `card` unread, set on the first ask.
    func readingSince(_ card: Thread.Card) -> Date {
        if let since = unreadSince[card.key] { return since }
        let now = Date()
        unreadSince[card.key] = now
        return now
    }

    /// Try again on a card that couldn't be read: its minute starts again, and all it may be missing is read once more: the
    /// chat's thread, which brings tafs cloud's mark, then what its cards name, their connections and their drafts.
    func readAgain(_ card: Thread.Card) async {
        unreadSince[card.key] = Date()
        await readAgainIfIdle()
        await readNamed()
    }

    /// planque's grant a card asks about, once read.
    func grant(for card: Thread.Card) -> AppConnections.Grant? {
        guard let id = card.grant else { return nil }
        return grants.first { $0.id == id }
    }

    /// Whether a newer approval in the chat asks about the same connection (`Thread.Page.replaced`).
    func replaced(_ card: Thread.Card) -> Bool {
        guard case .loaded(_, let page) = state else { return false }
        return page.replaced(card)
    }

    /// How a drive card reads (`Thread.Page.drive`).
    func drive(_ card: Thread.Card) -> Thread.Page.DriveCard {
        guard case .loaded(_, let page) = state else { return .asking }
        return page.drive(card)
    }

    /// An answer to `card` sent the old way, as a message (`Thread.Page.oldAnswer`).
    func oldAnswer(_ card: Thread.Card) -> String? {
        guard case .loaded(_, let page) = state else { return nil }
        return page.oldAnswer(card)
    }

    /// What "Taking shape" shows, from what Coach holds (`SetupShape`).
    func shape(_ words: Words) -> SetupShape? {
        guard isCoach, case .loaded(_, let page) = state else { return nil }
        return SetupShape(page: page, grants: grants, drafts: readDrafts, words)
    }

    /// A tool of a hand-over, by its approval's title, else in words, as the iPad's
    /// `toolTitle($0) ?? KIFFMapping.toolWords($0)` (SetupChatView.swift:1446).
    func toolWords(_ card: Thread.Card) -> [String] {
        card.tools.map { AppConnections.toolTitle($0, in: grants) ?? CallNames.toolWords($0) }
    }

    /// Coach's own chat, not a taf's: only it has conversations, and only its cards are answered.
    var isCoach: Bool { fixed == nil }

    /// The taf whose chat this is, by its name; nil in Coach's chat.
    var tafName: String? { fixed?.name }

    /// Where the next message goes, as the iPad's `setupTarget`: a new chat, the one shown, else
    /// the live one. Coach's all say they follow a new chat after a hand-over. A taf's chat
    /// goes to its live one.
    var target: ChatTarget {
        guard isCoach else { return .live }
        var target = fresh ? ChatTarget.new : chat.map { ChatTarget(session: $0) } ?? .live
        target.newChatAfterHandover = true
        return target
    }

    /// The reads of the chat in the order they began, and the latest of them drawn: a page read before one already drawn
    /// is older than it, and never drawn over it. A read that waited on a slow answer while the person sent a message, and
    /// Coach answered, would otherwise put back the chat from before that message, with its Approve on a card Coach took back.
    private var readsBegun = 0
    private var readDrawn = 0

    /// The chat shown, read, with its place among the reads begun (`newest`).
    private func readInOrder(_ coach: Coach) async throws -> (order: Int, page: Thread.Page?) {
        readsBegun += 1
        let order = readsBegun
        return (order, try await read(coach))
    }

    /// Whether the read in that place is the latest begun of those drawn so far; if it is, it's now the one drawn.
    private func newest(_ order: Int) -> Bool {
        guard order > readDrawn else { return false }
        readDrawn = order
        return true
    }

    /// The chat shown, read; nil while a new conversation has nothing to read.
    private func read(_ coach: Coach) async throws -> Thread.Page? {
        if fresh { return nil }
        // Only Coach's own thread carries the proof, as on the iPad.
        var signed: String?
        if trial { return try await cloud.trialThread(of: coach.id) }
        if isCoach, let make = proof { signed = await make() }
        return try await cloud.thread(of: coach.id, session: isCoach ? chat : nil, proof: signed, spoken: !isCoach)
    }

    /// A new conversation, as the iPad's `newSetupChat`: nothing in it until its first message.
    /// What's typed stays in the box.
    func newChat() {
        guard isCoach, case .loaded(let coach, _) = state else { return }
        leaving()
        conversation += 1
        following += 1
        streaming?.cancel()
        streaming = nil
        live = nil
        pending = nil
        stopped = nil
        planNeeded = nil
        // The Mac keeps a message refused for want of the AI consent as `pending`, where the
        // iPad puts it back in the composer: with `pending` gone, its consent ask goes too.
        consent = nil
        chat = nil
        fresh = true
        improving = nil
        state = .loaded(coach, .empty)
    }

    /// An improvement asked for before Coach was read: the iPad's `improveTaf` doesn't wait for
    /// Coach, so here it's kept and started once Coach is read.
    private var improveWhenRead: Improving?
    /// A new taf asked for before Coach was read: started once Coach is read, as an improvement is.
    private var newWhenRead = false

    /// Start a new taf, as the iPad's `startNewTaf` (AppModel.swift:6801-6804): a new
    /// conversation, so Coach mode's start shows, from wherever Coach is, open or not.
    func startNewTaf() {
        guard isCoach else { return }
        guard case .loaded = state else { newWhenRead = true; improveWhenRead = nil; return }
        newChat()
    }

    /// A job handed to Coach from the Overview or the gallery, as the iPad's `handRecipeToCoach`
    /// (AppModel.swift:8536-8542): a new conversation with the job's words in the box, to edit and
    /// send. Nothing is sent. Before Coach is read, the new conversation starts once it is, and the
    /// words wait in the box (`newChat` leaves the box as it is).
    func handRecipe(_ words: String) {
        guard isCoach else { return }
        startNewTaf()
        draft = words
    }

    /// Connected apps' Ask Coach, as the iPad's and Android's `askCoachToConnect`: a new conversation with `message` ("Help
    /// me connect {app} for a taf.") in the box, to edit and send. Nothing is sent. An app not listed: a new one, empty.
    func askToConnect(_ message: String?) {
        guard isCoach else { return }
        startNewTaf()
        draft = message ?? ""
    }

    /// Coach's past chats, for Previous conversations, as the iPad's `setupChats`.
    @Published private(set) var chats: [CoachChat] = []

    /// Reads Coach's past chats, as the iPad's `loadSetupChats` (AppModel.swift:7138-7143): a read
    /// that fails keeps the list as it was, and one that comes back after sign-out is dropped.
    /// The watch's conversations for Previous conversations (`WatchDaysModel`), read from this Coach's tafs cloud.
    func watchDays() -> WatchDaysModel { WatchDaysModel(cloud: cloud) }

    /// Whether the list of chats was read: "none" is said only of a list read whole and empty (`ChatsRead`).
    @Published private(set) var chatsRead: ChatsRead = .reading

    func loadChats() async {
        guard isCoach else { return }
        let gen = accountGeneration
        if chats.isEmpty { chatsRead = .reading }
        // Opened with Coach's panel in the same moment (Needs you's Open Coach), Coach isn't read yet: read it first, so the
        // list is asked for and not left empty.
        if case .loaded = state {} else { await load() }
        guard gen == accountGeneration else { return }
        // No Coach on this account yet: there are no chats, which is "none"; Coach not read: the list wasn't either, and why.
        switch state {
        case .notStarted: chatsRead = .read; return
        case .unread(let why): if chats.isEmpty { chatsRead = .failed(why) }; return
        case .loading: return
        case .loaded: break
        }
        guard case .loaded(let coach, _) = state else { return }
        do {
            let read = try await cloud.chatsRead(of: coach.id)
            guard gen == accountGeneration else { return }
            chats = read.chats
            chatsRead = .read
            if let words = read.delete { deleteWords = words }
        } catch {
            // A failed read keeps the list as it was; with none shown, it says it couldn't be read, never "none".
            guard gen == accountGeneration else { return }
            chatsRead = .failed(error.localizedDescription)
        }
    }

    /// tafs cloud's words for deleting a conversation, from the last chats-list read that sent them all; nil until one
    /// has, and then Delete isn't offered (the app has no words of its own for it), as the iPad's `chatDeleteWords`.
    @Published private(set) var deleteWords: ChatDeleteWords?

    /// Deletes one of Coach's conversations for good, after the person confirmed it in tafs cloud's words, as the iPad's
    /// `deleteSetupChat` (kiff/tafs#2107): gone (or never this person's, 404), it leaves both lists, the files opened full
    /// size go (`openedFiles`, only a cache), and the one shown gives way to a new conversation. Working or waiting on a
    /// card (409), it stays with the refusal's words; anything else keeps it with `failed` from the last read. Nil once
    /// gone, else why. Never asked without tafs cloud's words; an answer after sign-out says nothing.
    func delete(chat session: String) async -> String? {
        guard isCoach, case .loaded(let coach, _) = state, let words = deleteWords else { return nil }
        let gen = accountGeneration
        var failure: Error?
        do { try await cloud.deleteChat(session, of: coach.id) } catch { failure = error }
        guard gen == accountGeneration else { return nil }
        switch ChatDelete.outcome(failure, words: words, say: Words.app) {
        case .kept(let why):
            return why
        case .gone:
            let shown = shownSession == session
            chats.removeAll { $0.session == session }
            archivedChats.removeAll { $0.session == session }
            // Deleted for good: what was typed in it goes with it.
            boxes["chat:" + session] = nil
            trays["chat:" + session] = nil
            Self.removeOpenedFiles()
            if shown { newChat() }
            return nil
        }
    }

    /// Coach's archived chats, for Archived, as the iPad's `archivedSetupChats`.
    @Published private(set) var archivedChats: [CoachChat] = []

    /// The chat shown, by its session: the one opened, else the live chat's, as the iPad's
    /// `setupChat ?? setupThread.session`; nil for a new conversation. Needs you leaves a waiting chat
    /// shown here out while Coach is open (`NeedsYouCount.shown`).
    var shownSession: String? {
        if let chat { return chat }
        guard !fresh, case .loaded(_, let page) = state else { return nil }
        for item in page.items.reversed() {
            if case .message(let message, _) = item, let session = message.session { return session }
        }
        return nil
    }

    /// The chats set aside from Needs you this session, as the iPad's `setAsideChats`: Coach never
    /// goes on in one by itself. Kept in memory only.
    private var setAsideChats: Set<String> = []

    /// Coach's waiting chat, from Needs you's Open Coach, as the iPad's `openCoachWaiting`
    /// (AppModel.swift:7756-7760): Coach opens on that chat, where its card waits. Before Coach is
    /// read, it's the chat Coach opens on once read.
    func open(waiting session: String) async {
        guard isCoach, !session.isEmpty else { return }
        guard case .loaded = state else {
            let before = boxKey
            chat = session
            fresh = false
            // Before Coach is read, the box is the one it opens on: what was typed in it is this chat's.
            moveBox(from: before, to: boxKey)
            improveWhenRead = nil
            newWhenRead = false
            return
        }
        await open(chat: session)
    }

    /// Chats Needs you set aside, as the iPad's `setAsideCoach` after tafs cloud took it
    /// (AppModel.swift:7807-7812): one shown here gives way to a new conversation, since its next
    /// message would go on in the ended session, and Coach never opens one by itself again.
    func setAside(chats ended: Set<String>) {
        setAsideChats.formUnion(ended)
        if let shown = shownSession, ended.contains(shown) { newChat() }
    }

    /// Archives one of Coach's chats, as the iPad's `archiveSetupChat` (AppModel.swift:7533-7551):
    /// it leaves the list, and the one shown gives way to a new conversation. Nil once tafs cloud
    /// has taken it, else why, in the shared words. An answer after sign-out says nothing.
    func archive(chat session: String) async -> String? {
        guard isCoach, case .loaded(let coach, _) = state else { return Words.app("coach.not_archived_try_again") }
        let gen = accountGeneration
        do {
            try await cloud.archive(chat: session, of: coach.id)
        } catch {
            guard gen == accountGeneration else { return nil }
            return Words.app("taf.not_archived", ["why": NeedsYouModel.why(error)])
        }
        guard gen == accountGeneration else { return nil }
        let shown = shownSession == session
        chats.removeAll { $0.session == session }
        if shown { newChat() }
        return nil
    }

    /// Reads Coach's archived chats, as the iPad's `loadArchivedSetupChats`
    /// (AppModel.swift:7553-7559): a read that fails keeps the list as it was, and one that
    /// comes back after sign-out is dropped.
    func loadArchivedChats() async {
        guard isCoach, case .loaded(let coach, _) = state else { return }
        let gen = accountGeneration
        guard let read = try? await cloud.archivedChatsRead(of: coach.id), gen == accountGeneration else { return }
        archivedChats = read.chats
        if let words = read.delete { deleteWords = words }
    }

    /// Puts an archived chat back in the list, as the iPad's `unarchiveSetupChat`
    /// (AppModel.swift:7561-7577), then reads the list again. Nil once tafs cloud has taken it,
    /// else why.
    func putBack(chat session: String) async -> String? {
        guard isCoach, case .loaded(let coach, _) = state else { return Words.app("coach.not_put_back_try_again") }
        let gen = accountGeneration
        do {
            try await cloud.putBack(chat: session, of: coach.id)
        } catch {
            guard gen == accountGeneration else { return nil }
            return Words.app("taf.not_put_back", ["why": NeedsYouModel.why(error)])
        }
        guard gen == accountGeneration else { return nil }
        archivedChats.removeAll { $0.session == session }
        await loadChats()
        return nil
    }

    /// Why a past chat reopened from Previous conversations couldn't be read, as the iPad's
    /// `setupError` from `loadSetupThread`: the page shown stays, with this under it.
    @Published private(set) var notReopened: String?

    /// Opens one of Coach's past chats, as the iPad's `openSetupChat` (AppModel.swift:7124-7135):
    /// what was on its way belonged to the chat before; the chat is then read, as
    /// `loadSetupThread` reads it (:7328-7375): an answer after sign-out, or for a chat since left,
    /// is dropped, and a read that fails keeps the page shown and says why.
    func open(chat session: String) async {
        guard isCoach, case .loaded(let coach, _) = state else { return }
        leaving()
        // Opened again: a move it once made (a message tafs cloud moved on after a hand-over) no longer sends words on.
        boxMoves["chat:" + session] = nil
        conversation += 1
        following += 1
        streaming?.cancel()
        streaming = nil
        live = nil
        improving = nil
        chat = session
        fresh = false
        pending = nil
        // A consent ask belongs to the `pending` it drops, as in `newChat`.
        consent = nil
        stopped = nil
        notReopened = nil
        let gen = accountGeneration
        let mine = conversation
        do {
            let read = try await readInOrder(coach)
            guard gen == accountGeneration, mine == conversation else { return }
            if newest(read.order) { show(coach, read.page ?? .empty) }
        } catch {
            guard gen == accountGeneration, mine == conversation else { return }
            notReopened = NeedsYouModel.why(error)
        }
    }

    /// A new conversation on a taf, as the iPad's `improveTaf`.
    func improve(_ taf: Improving) {
        guard isCoach else { return }
        guard case .loaded = state else { improveWhenRead = taf; newWhenRead = false; return }
        newChat()
        improving = taf
    }

    /// Coach on a taf with these words in the box, nothing sent, as the iPad's `askCoachAbout`:
    /// only for someone who may use Coach and manages the taf.
    func ask(about taf: Improving, words: String, mayUseCoach: Bool, manages: Bool) {
        guard isCoach, mayUseCoach, manages else { return }
        improve(taf)
        draft = words
    }

    /// The sent message is on its way, as the iPad's `setupSending`.
    var sending: Bool { pending != nil && pending?.failed == nil }

    /// How long a sent message waits for the thread to have it, as the iPad's `SentMessages.kept`.
    static let kept: TimeInterval = 120

    /// Drops the sent message once the thread has it, as the iPad's `SentMessages.merge`: by
    /// tafs cloud's id for it when the send answered one; else by its words, written about
    /// when it was sent (`/improve` answers none); and in any case after `kept`.
    private func take(_ page: Thread.Page) {
        guard let sent = pending, sent.failed == nil else { return }
        if now().timeIntervalSince(sent.at) > Self.kept { pending = nil; return }
        if let id = sent.id {
            if page.has(message: id) { pending = nil }
        } else if page.hasPersons(sent.text, since: sent.at.addingTimeInterval(-Self.kept)) {
            pending = nil
        }
    }

    /// Nothing in this conversation and no taf it improves, as the iPad's `coachChatIsEmpty`:
    /// New conversation then has nothing to start.
    var chatIsEmpty: Bool { improving == nil && isEmpty }

    /// The new conversation's first message made its chat, as the iPad's `settleSetupChat`.
    private func settle(_ session: String) {
        guard fresh else { return }
        let before = boxKey
        chat = session
        fresh = false
        // The same conversation, now named: what's in its box follows it.
        moveBox(from: before, to: boxKey)
    }

    /// tafs cloud started a new chat for the message just sent, as the iPad's
    /// `followNewSetupChat`: the chat shown had handed a taf over. Coach goes on in the new
    /// one, with the message just sent; the old one stays tafs cloud's. True once it moved.
    private func followNew(_ session: String, newSession: Bool, _ coach: Coach) -> Bool {
        guard newSession, !session.isEmpty, let open = chat, open != session else { return false }
        let before = boxKey
        conversation += 1
        chat = session
        // The person opened nothing: tafs cloud moved their message to a new chat, and what they typed meanwhile goes too.
        moveBox(from: before, to: boxKey)
        fresh = false
        state = .loaded(coach, .empty)
        return true
    }

    /// Coach is at work: a message on its way, an answer being written, or tafs cloud says a
    /// run goes on. The box then asks for the next message, as on the iPad.
    var working: Bool {
        if live != nil || (pending != nil && pending?.failed == nil) { return true }
        if case .loaded(_, let page) = state { return page.working }
        return false
    }

    /// Nothing in the chat yet: the screen is Coach mode's start, as on the iPad.
    var isEmpty: Bool {
        switch state {
        case .notStarted: return true
        case .loaded(_, let page): return page.items.isEmpty && pending == nil && !working && stopped == nil
        case .loading, .unread: return false
        }
    }

    /// Coach improving a taf holds the files in its tray back, as the iPad's `improvementHoldsFiles`
    /// (AppModel.swift:5555): an improvement's first message carries none, since tafs cloud adds the
    /// taf to it. The words go alone, the files wait for the next message, and the box says so
    /// (`coach.improve_no_files`).
    var improvementHoldsFiles: Bool { files.heldBy(improving: improving != nil) }

    /// Whether Send goes: words, or files ready, and nothing that holds it (a file still going
    /// up, or files while the chat is at work, as the iPad's `holdsSend`). Files an improvement
    /// holds back hold nothing: the words go alone.
    /// What's written now waits for the internet: there's none, or something written before it here waits.
    private var waits: Bool { !trial && !improvementHoldsFiles && (!Internet.shared.here || !waitingHere.isEmpty) }

    /// Don't send: the message leaves the chat, its words back in this conversation's box, before what's there.
    func dontSend(_ id: String) {
        let key = boxKey
        guard var chat = waitingChats[key], let message = chat.box.dontSend(id) else { return }
        waitingChats[key] = chat.box.waiting.isEmpty ? nil : chat
        giveBack(message.text, to: key)
    }

    /// The internet is back: what waits goes, in every conversation, one send at a time. A new conversation, once named,
    /// is the chat it went into, and the one shown is read until Coach has answered, so the answer shows without anybody
    /// coming back. Lost again with no internet, it waits on; refused, its words go back to its box, with why.
    func sendWaiting() async {
        guard case .loaded(let coach, _) = state, Internet.shared.here, !sendingWaiting, !waitingChats.isEmpty else { return }
        sendingWaiting = true
        defer { sendingWaiting = false }
        let client = cloud
        for first in Array(waitingChats.keys) {
            var key = first
            // Each step on the box as it's stored, never on a copy written back after the send: what's written while one
            // goes stays behind it and goes next, and Don't send can't take back the one on its way.
            while waitingChats[key] != nil, let (message, target) = WaitingSend.begin(&waitingChats[key]!, limit: Outgoing.longest) {
                let sent: WaitingSent
                do {
                    let answer = try await client.send(message.text, to: coach.id, target: target, clientMessageID: message.id)
                    sent = .went(session: answer.session)
                } catch {
                    sent = Internet.shared.here ? .refused(why: CoachModel.why(error)) : .lost
                }
                // Signed out meanwhile: nothing of the last account's is kept.
                guard waitingChats[key] != nil, case .loaded = state else { return }
                switch WaitingSend.end(&waitingChats[key]!, message, target: target, sent) {
                case .went(let session):
                    if waitingChats[key]?.box.waiting.isEmpty == true { waitingChats[key] = nil }
                    if key == boxKey {
                        if let session, fresh { settle(session) }
                        await follow(coach)
                    } else if let session, key.hasPrefix("new:") || key.hasPrefix("sending:") {
                        moveBox(from: key, to: "chat:" + session)
                        key = "chat:" + session
                    }
                case .refused(let why, let given):
                    waitingChats[key] = nil
                    giveBack(given.map(\.text).joined(separator: "\n"), to: key)
                    if key == boxKey { stopped = why }
                case .waitsOn:
                    return
                }
            }
        }
    }

    /// The internet watched for its return, once: what waits goes then.
    private func watchInternet() {
        guard internetWatch == nil else { return }
        // A weak `self` read by a Task is refused by Swift 5.7: a box, a constant, read on the main actor.
        let me = WeakBox(self)
        internetWatch = Internet.shared.$here.removeDuplicates().filter { $0 }.sink { _ in
            Task { @MainActor in await me.object?.sendWaiting() }
        }
    }

    var canSend: Bool {
        if improvementHoldsFiles { return canSend(draft) }
        guard !files.holdsSend(working: working) else { return false }
        let ready = files.files.compactMap(\.ref)
        guard !ready.isEmpty else { return canSend(draft) }
        guard case .loaded = state else { return false }
        return Outgoing.text(draft, files: ready) != nil && (pending == nil || pending?.failed != nil)
    }

    private func canSend(_ text: String) -> Bool {
        guard case .loaded = state else { return false }
        return Outgoing.text(text) != nil && (pending == nil || pending?.failed != nil || steerableRun != nil)
    }

    /// The run a message written now goes to (Tafs Live, kiff/tafs docs/chat.md "Writing while the taf works"): the taf's
    /// run at work in this chat, as tafs cloud names it. Not for a trial's turn, an improvement's first message or files,
    /// which always go as a message of their own.
    var steerableRun: String? {
        guard !trial, improving == nil, case .loaded(_, let page) = state, let run = page.workingRun else { return nil }
        return run
    }

    /// Writes to the run at work, once, with `hold`, as Windows' `TafSteer`: it reads it at its next step, or tafs cloud
    /// keeps it for this chat and sends it as the next message once the taf is done. Then the thread is read again, so
    /// its `steering` says where the words are. Never sent twice from here.
    private func steer(_ text: String, run: String, to coach: Coach) async {
        draft = ""
        steerNotice = nil
        // One id per message: the same words sent again after a failure keep theirs, so a send that reached tafs cloud
        // before the answer was lost is never taken twice.
        let id = steerTry?.text == text ? steerTry?.id ?? UUID().uuidString : UUID().uuidString
        steerTry = (text, id)
        // Its conversation is taken before the wait: words that don't go come back only while it's still the one shown,
        // never into another opened meanwhile.
        let mine = conversation, box = boxKey
        do {
            _ = try await cloud.steer(coach.id, run: run, text: text, id: id)
            steerTry = nil
            guard mine == conversation else { return }
            await reload(coach)
        } catch let refusal as CloudRefusal where refusal.status == 409 && refusal.code == "held_full" {
            // The words go back to their own box; why is said only while its conversation is shown.
            giveBack(text, to: box)
            guard mine == conversation else { return }
            steerNotice = refusal.error ?? refusal.words ?? Self.why(refusal)
        } catch {
            giveBack(text, to: box)
            guard mine == conversation else { return }
            steerNotice = Self.why(error)
        }
    }

    /// A message a stopped run never read, sent again as a new message (the "Not sent" row's Retry, as Windows').
    func sendAgain(_ text: String) async {
        guard case .loaded(let coach, _) = state, let text = Outgoing.text(text) else { return }
        await deliver(text, to: coach)
    }

    /// Sends one of the start screen's examples as it is, as the iPad's `submitSetup`.
    func send(example: String) async {
        guard case .loaded(let coach, _) = state, canSend(example), let text = Outgoing.text(example) else { return }
        await deliver(text, to: coach)
    }

    /// Sends what the person wrote. It stays in view, as written, until the thread has it;
    /// if it doesn't go, it stays with why, to send again.
    func send() async {
        guard case .loaded(let coach, _) = state, canSend else { return }
        // No internet, or something written before it in this conversation waits: this one waits too, in order. Words only:
        // files stay in the tray for a message sent online. Coach's chats and each taf's own; never a trial's turn or an
        // improvement's first.
        if waits, let text = Outgoing.text(draft) {
            let key = boxKey
            var chat = waitingChats[key] ?? WaitingChat(target: target)
            chat.box.wait(WaitingMessage(id: UUID().uuidString, text: text))
            waitingChats[key] = chat
            draft = ""
            return
        }
        // An improvement's first message goes without them: they stay in the tray for the next
        // one, as the iPad's `send` (SetupChatView.swift:825-826).
        // The conversation it's written in, taken now: words and files that don't go come back to its box and its tray,
        // never another conversation's, even if that one is shown by then.
        let box = takeBox()
        if improvementHoldsFiles {
            guard let text = Outgoing.text(draft) else { return }
            draft = ""
            if !(await deliver(text, to: coach)) { giveBack(text, to: box) }
            return
        }
        // Written while the taf works, words only: it goes to the run at work (Tafs Live).
        if let run = steerableRun, files.files.isEmpty, let text = Outgoing.text(draft) {
            await steer(text, run: run, to: coach)
            return
        }
        // A message with files goes as a message of its own, with the ready ones, as the iPad's
        // `submitSetup` (AppModel.swift:7825-7826); ones that failed stay in the tray.
        let taken = files.take()
        let refs = taken.compactMap(\.ref)
        guard let text = refs.isEmpty ? Outgoing.text(draft) : Outgoing.text(draft, files: refs) else {
            files.putBack(taken)
            return
        }
        draft = ""
        if refs.isEmpty {
            if !(await deliver(text, to: coach)) { giveBack(text, to: box) }
            return
        }
        fileNotice = nil
        // Not taken: left with its own composer, files and all (SetupChatView.swift:790-795).
        if !(await deliver(text, to: coach, files: refs)) {
            giveBack(text, to: box)
            putBack(taken, to: box)
        }
    }

    /// A case the taf's running list names, read whole for its record (read only: the record has no buttons).
    func doorCase(taf: String, case id: String) async throws -> DoorCase {
        let client = cloud
        return try await client.doorCase(taf, case: id)
    }

    /// One page of a taf's running list (`HandlingPage`): the first with no cursor, then each `next`.
    func handlingPage(taf: String, cursor: String?) async throws -> HandlingPage {
        let client = cloud
        return try await client.handlingPage(taf, cursor: cursor)
    }

    /// A taf's live dial, for an app event card's stop: read only, since approving the event is the phone's.
    func knob(taf: String) async throws -> Knob {
        let client = cloud
        return try await client.knob(of: taf)
    }

    /// A door Coach drafted, read from tafs cloud, as the iPad's `DoorDraftCard.read`: nil when its answer holds none
    /// this app can draw. Read only: approving it is the phone's.
    func doorDraft(taf: String, draft: String) async throws -> DoorDraft? {
        let client = cloud
        return try await client.doorDraft(of: taf, draft: draft)
    }

    // MARK: Files (the iPad's AppModel.swift:4723-4835)

    /// Where this chat's files go on tafs cloud: Coach's, or the taf's. Nil where nothing can be
    /// attached: before the chat is read, a new conversation that improves a taf, whose first
    /// message tafs cloud writes, or a version's trial chat, as the iPad's `filesTarget`
    /// (`trialChats[tafID] == nil`).
    var filesTarget: String? {
        guard !trial, case .loaded(let coach, _) = state else { return nil }
        if isCoach { return improving == nil ? coach.id : nil }
        return coach.id
    }

    /// Adds a file to the next message and uploads it, as the iPad's `attach(_:to:)`: declared
    /// to tafs cloud, which checks its type and size, then its bytes straight to storage. One
    /// that can't go says why in the tray, and is left out of the message. One that comes back
    /// after sign-out is the session before's: dropped.
    func attach(_ file: PreparedFile) async {
        guard let target = filesTarget else { return }
        fileNotice = nil
        guard files.count < FilePrep.perMessage else {
            fileNotice = Words.app("chat.message_carries_most_files", ["per_message": String(FilePrep.perMessage)])
            return
        }
        let pending = PendingFile(id: UUID(), name: file.name, mediaType: file.mediaType, thumbnail: file.thumbnail, state: .uploading,
                                  data: file.data, preview: ChatPhotos.isPhoto(file.mediaType) ? file.data : nil)
        // The tray it's picked in: the upload may end after another conversation is shown, or this one was named.
        let tray = boxKey
        files.add(pending)
        await upload(pending.id, file.data, name: file.name, mediaType: file.mediaType, target: target, tray: tray)
    }

    /// Sends one tray file's bytes up and says how it went, wherever its tray is by then. One the network kept from going
    /// says so in our own short words, keeps its bytes, and goes again by itself once the network is back.
    private func upload(_ id: UUID, _ data: Data, name: String, mediaType: String, target: String, tray: String) async {
        let gen = accountGeneration
        let state: PendingFile.State
        var offline = false
        do {
            let (ref, upload) = try await cloud.attach(target, mediaType: mediaType, name: name, size: data.count, sha256: FilePrep.sha256(data))
            // A session that ended while it was declared puts no bytes up, as the iPad's check
            // after each wait (AppModel.swift:4766).
            guard gen == accountGeneration else { return }
            try await store.put(data, to: upload)
            state = .ready(ref)
        } catch {
            offline = Self.isOffline(error)
            state = .failed(offline ? Words.app("sign_in.relink.no_connection") : Self.fileWhy(error))
        }
        guard gen == accountGeneration else { return }
        let at = trays.first(where: { $0.value.files.contains { $0.id == id } })?.key ?? tray
        trays[at]?.settle(id, state, offline: offline)
        if offline { watchNetworkForFiles() }
    }

    /// A failure for want of a network, not an answer from tafs cloud or storage, as the iPad's.
    nonisolated static func isOffline(_ error: Error) -> Bool {
        let network: Set<URLError.Code> = [.networkConnectionLost, .notConnectedToInternet, .timedOut, .cannotConnectToHost,
                                           .cannotFindHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff]
        return (error as? URLError).map { network.contains($0.code) } ?? false
    }

    /// A tray file that didn't go up goes again, at once: the person clicked Try again, or the network is back.
    func retryFile(_ id: UUID) async {
        guard !trial, case .loaded(let coach, _) = state,
              let tray = trays.first(where: { $0.value.files.contains { $0.id == id } })?.key,
              let file = trays[tray]?.retrying(id), let data = file.data else { return }
        await upload(id, data, name: file.name, mediaType: file.mediaType, target: coach.id, tray: tray)
    }

    /// Every tray file the network kept from going goes again: the network is back.
    func retryFilesWaitingForNetwork() async {
        let waiting = trays.values.flatMap { $0.files.filter(\.waitsForNetwork).map(\.id) }
        for id in waiting { await retryFile(id) }
    }

    /// Watches for the network to come back once a file failed for want of it; one watch for this chat.
    private var filesNetwork: NWPathMonitor?
    /// Off in the tests, which call `retryFilesWaitingForNetwork` themselves.
    static var watchesNetworkForFiles = true
    private func watchNetworkForFiles() {
        guard Self.watchesNetworkForFiles, filesNetwork == nil else { return }
        let monitor = NWPathMonitor()
        // A weak `self` read by a Task is refused by Swift 5.7: a box, a constant, read on the main actor.
        let me = WeakBox(self)
        monitor.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in await me.object?.retryFilesWaitingForNetwork() }
        }
        monitor.start(queue: .global(qos: .utility))
        filesNetwork = monitor
    }

    /// A file picked that can't be attached: said in the tray, never uploaded.
    func refuseFile(_ problem: Error) {
        fileNotice = Self.fileWhy(problem)
    }

    func removeFile(_ id: UUID) {
        files.remove(id)
    }

    /// A file taken out wherever it waits: the tray it was picked in, even when another conversation is shown now or
    /// its tray moved to a new key (`mergeBox`). A photo opened from the tray is removed this way, never from the tray
    /// on screen when Remove is pressed.
    func removePicked(_ id: UUID) {
        for key in trays.keys where trays[key]?.files.contains(where: { $0.id == id }) == true {
            var tray = trays[key] ?? ChatFiles()
            tray.remove(id)
            trays[key] = tray.isEmpty ? nil : tray
        }
    }

    /// A file the person attached, downloaded to open full size, as the iPad's `openFile`: a
    /// temporary copy under its own name, removed at sign-out. Nil when it couldn't be read; the
    /// notice says why.
    /// `quietly`: a photo the thread reads as it draws it says nothing when it can't; a click on it says why.
    func openFile(_ ref: AttachmentRef, quietly: Bool = false) async -> URL? {
        guard case .loaded(let coach, _) = state else { return nil }
        // A photo the thread already drew is read once: the copy it wrote is the one that opens, shares and downloads.
        if let kept = keptCopy(ref), FileManager.default.fileExists(atPath: kept.path) { return kept }
        // A file read after sign-out is the session before's: nothing is written or opened.
        let gen = accountGeneration
        do {
            let url = try await cloud.attachmentURL(coach.id, file: ref.id)
            guard gen == accountGeneration else { return nil }
            // Read only over https, whatever address tafs cloud answers: a photo is read as the thread draws it, with no click.
            guard url.scheme?.lowercased() == "https" else { throw KIFFError.unreadable }
            let data = try await store.get(url)
            guard gen == accountGeneration else { return nil }
            // tafs cloud's id and the file's name, each made one safe component, so the copy stays in its own folder
            // whatever the server sends ("../x", "/etc/x", ".."), as the Android app does.
            guard let account = Self.accountFiles(cloud.session.tenant), let dir = LocalName.file(ref.id, in: account, fallback: "attachment"),
                  let local = LocalName.file(ref.name, in: dir) else { throw KIFFError.unreadable }
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: local, options: .atomic)
            return local
        } catch {
            guard gen == accountGeneration, !quietly else { return nil }
            fileNotice = Words.app("chat.file.not_opened", ["file": ref.name, "why": Self.fileWhy(error)])
            return nil
        }
    }

    /// Where `openFile` writes a file's copy: under this account's own folder, its own folder by tafs cloud's id, under its
    /// name, each one safe component. Another account's copy on this Mac is never found here, nor opened before a read.
    func keptCopy(_ ref: AttachmentRef) -> URL? {
        guard let account = Self.accountFiles(cloud.session.tenant),
              let dir = LocalName.file(ref.id, in: account, fallback: "attachment") else { return nil }
        return LocalName.file(ref.name, in: dir)
    }

    /// An account's own folder of opened files, one safe component of its id.
    static func accountFiles(_ tenant: String) -> URL? { LocalName.file(tenant, in: openedFiles, fallback: "account") }

    /// Where files opened full size are copied: removed at sign-out, so nothing a person attached
    /// stays on the Mac after them (the iPad's `openedFiles`).
    static let openedFiles = FileManager.default.temporaryDirectory.appendingPathComponent("attachments", isDirectory: true)

    static func removeOpenedFiles() {
        try? FileManager.default.removeItem(at: openedFiles)
    }

    /// Why a file didn't go or open: its own words, else tafs cloud's, as the iPad's
    /// `localizedDescription`.
    static func fileWhy(_ error: Error) -> String {
        (error as? FileProblem)?.message ?? why(error)
    }

    /// Answers a card with one of its options. A card that no longer waits is read again as
    /// it is; any other refusal stays on the card with why.
    func answer(_ card: Thread.Card, with option: Thread.Card.Option) async {
        guard case .loaded(let coach, let page) = state, answering == nil, card.waitsForPerson else { return }
        answering = card.key
        defer { answering = nil }
        // An Agree over KIFF's rows names them and carries a fresh signed planque read, so tafs cloud rebuilds them. It's
        // judged on the page it's sent from: a chat read again since the tap that no longer offers Agree sends nothing.
        let agree = option.value == "agree"
        if agree && !page.mayAgree(card) { return }
        let rowsDigest = agree ? page.agreedRowsDigest(card) : nil
        // The planque read goes only with a rows digest, as on the iPhone and Android.
        let proof = rowsDigest != nil ? await proof?() : nil
        do {
            try await cloud.answer(card, with: option, in: coach.id, rowsDigest: rowsDigest, proof: proof)
            notAnswered[card.key] = nil
            await follow(coach)
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            // Refused for a reason tafs cloud words: KIFF's rows changed or there are none, the taf changed since its Start
            // card, or there's no plan. Its own words say so, over the card read again, for every refusal it words.
            notAnswered[card.key] = Thread.Card.served(refusal.words)
            await reload(coach)
        } catch {
            notAnswered[card.key] = Self.why(error)
        }
    }

    /// The card an answer for `id` is for, as the iPad's `cardRef` (AppModel.swift:6708-6711): the
    /// one waiting under that id, since Coach can use an id again, else the latest.
    func cardRef(_ id: String) -> Thread.Card? {
        guard case .loaded(_, let page) = state else { return nil }
        let cards = page.items.compactMap { item -> Thread.Card? in if case .card(let card, _) = item { return card } else { return nil } }
        return cards.last { $0.id == id && $0.answerState == nil } ?? cards.last { $0.id == id }
    }

    /// The key a card's answer goes by, its `cardRef`'s: what's on its way and why it didn't go.
    func refKey(_ card: Thread.Card) -> String { cardRef(card.id)?.key ?? card.key }

    /// Answers a questions card with every one of its questions answered, as the iPad's
    /// `answer(_:_:)` (AppModel.swift:8355-8385): only in Coach's chat (`setupTaf`), for someone
    /// who may use Coach (`mayUseCoach`, Keyboard.swift:70), to the card its id names now
    /// (`cardRef`), in that card's chat. Whatever `waits` says, a card with no answer is answered,
    /// as the iPad's `QuestionsCard`. The run that waited goes on in the chat tafs cloud names
    /// (`settleSetupChat`), and it's followed. A card that no longer waits is read again as it is;
    /// one refused for want of the AI-data consent stays quiet; anything else, a refusal too, says
    /// the answer didn't reach Setup. An answer that comes back after sign-out is the session
    /// before's: it's dropped.
    func answer(_ card: Thread.Card, questions answers: [String: QuestionAnswers.Answer], mayUseCoach: Bool) async {
        guard isCoach, mayUseCoach, case .loaded(let coach, _) = state, answering == nil else { return }
        guard let ref = cardRef(card.id), ref.answerState != "answered", ref.isQuestions,
              answers.count == ref.questions.count else { return }
        answering = ref.key
        defer { answering = nil }
        let gen = accountGeneration
        do {
            let answered = try await cloud.answer(ref, questions: answers, in: coach.id)
            guard gen == accountGeneration else { return }
            notAnswered[ref.key] = nil
            settle(answered.session)
            await followAnswered(answered.run, coach)
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            guard gen == accountGeneration else { return }
            notAnswered[ref.key] = nil
            await reload(coach)
        } catch let refusal as CloudRefusal where refusal.code == TafsCloud.aiConsentRequired {
            // Refused for want of the AI-data consent: the card stays as it was, its answers as
            // chosen, with nothing said, as the iPad's (AppModel.swift:8372-8376).
            guard gen == accountGeneration else { return }
            notAnswered[ref.key] = nil
        } catch {
            // Anything else, a refusal too, as the iPad's `answerDidNotReachSetup` (:8377-8381).
            guard gen == accountGeneration else { return }
            notAnswered[ref.key] = Words.app("coach.answer_did_not_reach_setup")
        }
    }

    /// The run an answer started, followed as it's written, as the iPad's `followAnswered`
    /// (AppModel.swift:9545-9556): its stream from the first event, drawn as an answer being
    /// written. A stream that can't open leaves the thread to be read until the run ends.
    private func followAnswered(_ run: String, _ coach: Coach) async {
        let mine = conversation
        if let streamer, let request = cloud.resumeRequest(coach.id, run: run), let opened = try? await streamer.lines(request) {
            guard mine == conversation else { return }
            let task = Task { await self.stream(opened, coach, mine, ownsPending: false) }
            streaming = task
            await task.value
            return
        }
        await follow(coach)
    }

    /// Says no to an approval or a sign-in. It grants nothing, so any Mac may.
    /// This Mac's security key's assertion for a tafs cloud route (`KeyAct`), named in its PIN sheet; nil without one.
    var signWithKey: ((KeyAct, String) async throws -> String)?

    /// What a drafted door's approval came to: the door and its first key, or the line to show.
    enum DoorApproval { case added(CloudClient.AddedAPIDoor), said(String, ok: Bool), closed }

    /// Coach's drafted door approved on the security key, as the iPad's `approveDoorDraft`: the draft's canonical `body`,
    /// signed and sent as it is (`KeyAct.addDraftedAPIDoor`). A used draft says so in the ok colour; a lapsed one in tafs
    /// cloud's words; a door that needs the phone's approval key (`critical_key_required`) says to approve there.
    func approveDoorDraft(taf: String, draft: DoorDraft, tafName: String) async -> DoorApproval {
        guard let sign = signWithKey, !draft.body.isEmpty else { return .said(Words.app("approval.device_can_not_approve_approve"), ok: false) }
        let act = KeyAct.addDraftedAPIDoor(taf: taf, body: draft.body)
        do {
            let assertion = try await sign(act, act.title(Words.app, device: draft.name + "|" + tafName))
            return .added(try await cloud.addDraftedDoor(act, assertion: assertion))
        } catch is CancellationError {
            return .closed
        } catch is ApproveOnPhone {
            return .said(Words.app("approval.device_can_not_approve_approve"), ok: false)
        } catch let refusal as CloudRefusal where refusal.code == "critical_key_required" {
            return .said(Words.app("approval.device_can_not_approve_approve"), ok: false)
        } catch let refusal as CloudRefusal where refusal.code == "draft_used" {
            return .said(refusal.words ?? Self.why(refusal), ok: true)
        } catch {
            return .said((error as? CloudRefusal)?.words ?? Self.why(error), ok: false)
        }
    }

    /// This Mac's security key, for an act KIFF takes from it (`KeyAct`), named in its PIN sheet; nil without one.
    var approveWithKey: ((KeyAct, String) async throws -> Data)?
    /// The device key's signature over a KIFF request (`AccountClient.sign`), for what an approval reports back.
    var signRequest: ((HTTPRequest) throws -> String)?

    /// Whether this card offers the Card step's Approve here (`SetupApproval.offered`), with the version the card drew.
    func cardStepOffered(_ card: Thread.Card) -> Bool {
        guard approveWithKey != nil, signRequest != nil, card.type == "approval" else { return false }
        // A taf with no app: tafs cloud's checked words and this Mac's own read of KIFF's draft must agree, as every app's
        // rule (vectors/approve-offered.json). A draft whose Cards weren't read is never taken as holding none.
        if card.grant == nil { return SetupApproval.noAppApprovable(card, draft: card.draft.flatMap { drafts[$0]?.draft }) }
        return SetupApproval.offered(connected: card.connected, cardNext: card.signs?.cardNext == true, draft: card.draft,
                                     shownDraft: card.draft.flatMap { drafts[$0]?.draft }.flatMap { $0.wordsMissing ? nil : $0.version })
    }

    /// Approve on an approval card's Card step (`SetupApproval`), as the iPad's `approve(_:shown:shownDraft:)` for
    /// `cards`: tafs cloud is asked with this Mac's planque read proof; an ask is signed only when it's the Card's, for
    /// the draft and version drawn, with exactly the message this Mac builds; then KIFF's draft confirm on the security
    /// key, and what came of it reported, signed by the device key. The connection's step is never signed here.
    func approveCard(_ card: Thread.Card) async {
        guard case .loaded(let coach, _) = state, answering == nil, cardStepOffered(card),
              let draft = card.draft, let read = drafts[draft]?.draft, !read.wordsMissing, let shown = Optional(read.version),
              let approve = approveWithKey,
              let sign = signRequest else { return }
        // A pick whose KIFF lines haven't come yet: nothing is signed (KIFF would refuse it), and the key isn't asked.
        if kindsWaiting(draft, version: shown) {
            notAnswered[card.key] = Words.app("connect.reading_request")
            return
        }
        // A pick the draft read now no longer serves: nothing is asked or signed (neither the picks left nor the plain draft,
        // as neither was the preview shown). The picks and their preview go, and the card says it changed, as Android's.
        if dropsUnservedPicks(draft, version: shown, drawn: read) {
            notAnswered[card.key] = Words.app("version.out_of_date_card")
            return
        }
        answering = card.key
        defer { answering = nil }
        notAnswered[card.key] = nil
        let tenant = cloud.session.tenant
        let gen = accountGeneration
        do {
            let decision = try await cloud.approval(taf: coach.id, component: card.id,
                                                    body: .init(grant: card.grant, draft: draft, shownDraft: shown, session: card.session),
                                                    proof: await proof?())
            guard gen == accountGeneration else { return }
            switch decision.outcome {
            case "answered":
                notAnswered[card.key] = nil
                await follow(coach)
            case "read_again":
                // What the card showed is out of date: the draft is read again, and nothing is signed.
                notAnswered[card.key] = decision.note ?? Words.app("version.out_of_date_card")
                drafts[draft] = nil
                await reload(coach)
            case "sign":
                guard let ask = decision.ask, SetupApproval.signsHere(ask, draft: draft, shownDraft: shown, tenant: tenant) else {
                    // Not the Card's step (the connection's is the phone's), or not what this card shows: nothing signed.
                    notAnswered[card.key] = Words.app("approval.device_can_not_approve_approve")
                    return
                }
                var came = SetupApproval.ReportBody(result: "confirmed", session: decision.session ?? card.session)
                // The person's kinds go with it, in the bytes the security key signs (kiff/cloud k4 › the setup's one approval).
                let kinds = kindsToSign(draft, version: shown, drawn: read)
                do {
                    _ = try await approve(kinds.map { .confirmDraftKinds(id: draft, version: shown, kinds: $0) } ?? .confirmDraft(id: draft, version: shown), ask.reason)
                } catch is CancellationError {
                    return
                } catch is ApproveOnPhone {
                    notAnswered[card.key] = Words.app("approval.device_can_not_approve_approve")
                    return
                } catch {
                    came = SetupApproval.ReportBody(result: "failed", why: Self.why(error), session: decision.session ?? card.session)
                    if kinds != nil { await readKindsAgain(draft, version: shown) }
                }
                let reported = try await cloud.approvalReport(taf: coach.id, component: card.id, ask: ask.id, body: came,
                                                              proof: await proof?(), sign: sign)
                notAnswered[card.key] = came.result == "confirmed" ? nil : (reported.note ?? came.why)
                await follow(coach)
            default:
                notAnswered[card.key] = Words.app("coach.unknown_answer")
            }
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            await reload(coach)
        } catch {
            notAnswered[card.key] = Self.why(error)
        }
    }

    /// Whether this card's Card is asked of the phone, where this Mac can't sign it (`SetupApproval.phoneCardAsk`): never where
    /// the Card step's own Approve is offered here, and never with the person's kinds picked.
    func cardPhoneAskable(_ card: Thread.Card) -> Bool {
        guard !cardStepOffered(card), let id = card.draft else { return false }
        let draft = drafts[id]?.draft
        let picks = draft.map { kindPicks[Self.kindPicksKey(id, version: $0.version)]?.isEmpty == false } ?? false
        return SetupApproval.phoneCardAsk(card, state: ApprovalLines.state(card, grant: grant(for: card)), replaced: replaced(card),
                                          grant: grant(for: card), draft: draft, picksKinds: picks)
    }

    /// Whether this card is a taf with no app whose Card the phone's own Coach approves (`SetupApproval.noAppOnPhone`).
    func noAppOnPhone(_ card: Thread.Card) -> Bool {
        guard let id = card.draft else { return false }
        return SetupApproval.noAppOnPhone(card, draft: drafts[id]?.draft)
    }

    /// Approve on an approval card's Card step, on a Mac that can't sign it (tafs-windows' `OnPhoneAsync`): tafs cloud is asked
    /// first, as `approveCard` asks it, with this Mac's planque read proof; an ask is taken only when it's the Card's, for the
    /// draft and version drawn (`SetupApproval.signsHere`). Then KIFF's confirm of the draft, at the version drawn, the very
    /// request this Mac's key would sign (`KeyAct.confirmDraft`), is asked of the phone (`PhoneAsk`): the phone reads the draft
    /// itself and signs that version or nothing. Signed there, tafs cloud is told of the same tap again, with a fresh proof:
    /// it reads the Card at KIFF and answers Coach, so this Mac never says it's approved. A Card signed already is only told
    /// of, and never asked again.
    func approveCardOnPhone(_ card: Thread.Card, account: AccountClient) async {
        let key = card.key
        guard case .loaded(let coach, _) = state, answering == nil, askingPhoneGrant == nil, cardAskers[key]?.waits != true,
              cardPhoneAskable(card), let draft = card.draft, let read = drafts[draft]?.draft else { return }
        let shown = read.version
        let tenant = cloud.session.tenant
        let gen = accountGeneration
        let tapped = SetupApproval.AskBody(grant: card.grant, draft: draft, shownDraft: shown, session: card.session)
        notAnswered[key] = nil
        askingPhoneGrant = key
        let decision: SetupApproval.Decision
        do {
            decision = try await cloud.approval(taf: coach.id, component: card.id, body: tapped, proof: await proof?())
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            guard gen == accountGeneration else { return }
            askingPhoneGrant = nil
            await reload(coach)
            return
        } catch {
            guard gen == accountGeneration else { return }
            askingPhoneGrant = nil
            notAnswered[key] = Self.why(error)
            return
        }
        guard gen == accountGeneration else { return }
        askingPhoneGrant = nil
        switch decision.outcome {
        case "answered":
            notAnswered[key] = nil
            await follow(coach)
            return
        case "read_again":
            // What the card showed is out of date: the draft is read again, and nothing is asked.
            notAnswered[key] = decision.note ?? Words.app("version.out_of_date_card")
            drafts[draft] = nil
            await reload(coach)
            return
        case "sign":
            break
        default:
            notAnswered[key] = Words.app("coach.unknown_answer")
            return
        }
        // Signed already: this tap only told tafs cloud, and nothing is asked or signed twice.
        if read.signed {
            notAnswered[key] = decision.note ?? Words.app("version.out_of_date_card")
            drafts[draft] = nil
            await reload(coach)
            return
        }
        // Not the Card's step (the connection's is its own ask), or not what this card shows; or the person's kinds, which
        // the phone's confirm of the draft as it stands would lose: nothing is asked.
        guard let ask = decision.ask, SetupApproval.signsHere(ask, draft: draft, shownDraft: shown, tenant: tenant),
              kindsToSign(draft, version: shown, drawn: read) == nil,
              let confirm = Ask.of(.confirmDraft(id: draft, version: shown)) else {
            notAnswered[key] = Words.app("approval.device_can_not_approve_approve")
            return
        }
        // Declined, cancelled, refused or no answer: the ask's own line says which.
        guard await askOnCard(key, account: account, { confirm }) == .approved, gen == accountGeneration else { return }
        do {
            let again = try await cloud.approval(taf: coach.id, component: card.id, body: tapped, proof: await proof?())
            guard gen == accountGeneration else { return }
            if again.outcome == "answered" {
                notAnswered[key] = nil
                await follow(coach)
            } else {
                notAnswered[key] = again.note ?? (again.outcome == "read_again" ? Words.app("version.out_of_date_card") : nil)
                drafts[draft] = nil
                await reload(coach)
            }
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            guard gen == accountGeneration else { return }
            await reload(coach)
        } catch {
            guard gen == accountGeneration else { return }
            notAnswered[key] = Self.why(error)
        }
        guard gen == accountGeneration else { return }
        settleCardAsk(key)
    }

    func decline(_ card: Thread.Card) async {
        guard case .loaded(let coach, _) = state, answering == nil, card.grants || card.appEvent != nil else { return }
        // A sign-in while it waits; an approval as the iPad offers Decline, failed ones answered too; an app event's Not now
        // while it's unanswered.
        if card.appEvent != nil {
            guard card.answerState == nil else { return }
        } else if card.type == "approval" {
            guard ApprovalLines.declinable(card, ApprovalLines.state(card, grant: grant(for: card)), replaced: replaced(card), grant: grant(for: card)) else { return }
        } else {
            guard card.waitsForPerson else { return }
        }
        answering = card.key
        defer { answering = nil }
        do {
            try await cloud.decline(card, in: coach.id)
            notAnswered[card.key] = nil
            await follow(coach)
        } catch let refusal as CloudRefusal where refusal.status == 409 {
            notAnswered[card.key] = nil
            await reload(coach)
        } catch {
            notAnswered[card.key] = Self.why(error)
        }
    }

    /// Sends the message that didn't go, again. If the first try reached tafs cloud after all
    /// (its answer was lost), the thread already has it: then nothing is sent a second time.
    func retry() async {
        guard case .loaded(let coach, _) = state, let tried = pending, tried.failed != nil else { return }
        // Its conversation and id are taken before the wait: another conversation opened meanwhile gets nothing of it.
        let mine = conversation, id = pendingMessageID, box = boxKey
        if let read = try? await readInOrder(coach), let page = read.page, page.hasPersonsLast(tried.text, since: tried.at) {
            guard mine == conversation else { return }
            pending = Pending(text: tried.text, at: tried.at)
            // Drawn only if no newer read was drawn meanwhile; the message is found sent either way.
            if newest(read.order) { show(coach, page) }
            pending = nil
            if page.working { await follow(coach) }
            return
        }
        // Another conversation by now: nothing is sent. Leaving gave the words back to their own box, since the row went.
        guard mine == conversation else { return }
        if !(await deliver(tried.text, to: coach, firstTried: tried.at, messageID: id)) { giveBack(tried.text, to: box) }
    }

    /// The person read the consent's words and allows AI use: then their message goes.
    func allowAI() async {
        guard let asked = consent, case .loaded(let coach, _) = state else { return }
        // A message with files refused for the consent went back to the composer: Allow then
        // only allows, and the words and files wait there to send again, as the iPad's consent
        // screen (AppModel.swift:6791-6800, 7767-7773).
        guard let text = pending?.text else {
            consent = nil
            do { try await cloud.allowAI(version: asked.version) } catch { fileNotice = Self.why(error) }
            return
        }
        consent = nil
        // The message's conversation and id are taken before the wait. Opened another meanwhile: AI use is allowed all the
        // same, and only the message waits; it never goes to the conversation on screen.
        let mine = conversation, id = pendingMessageID, at = pending?.at, box = boxKey
        do {
            try await cloud.allowAI(version: asked.version)
            guard mine == conversation else { giveBack(text, to: box); return }
            if !(await deliver(text, to: coach, firstTried: at, messageID: id)) { giveBack(text, to: box) }
        } catch {
            guard mine == conversation else { giveBack(text, to: box); return }
            pending?.failed = Self.why(error)
        }
    }

    /// Not now: nothing is allowed, and the message stays unsent. Only while the consent is
    /// being asked: a sheet that closes after Allow calls this late, and then it does nothing.
    func declineAI() {
        guard consent != nil else { return }
        consent = nil
        pending?.failed = ""
    }

    /// Sends a message, with its files when it has some. False when a message with files
    /// wasn't taken: it goes back to the composer, files and all, with why, as the iPad's
    /// `deliverSetupOnce` (AppModel.swift:7781-7790); one without files stays as not sent. False too when it wasn't taken
    /// once another conversation is shown: the caller gives the words back to the box they were written in.
    @discardableResult
    private func deliver(_ text: String, to coach: Coach, firstTried: Date? = nil, files sent: [AttachmentRef] = [],
                         messageID: String? = nil) async -> Bool {
        // The card above the input when the person sent, before their own line stands below it (`Thread.openQuestionAbove`).
        var shown: [Thread.Item] = []
        if case .loaded(_, let page) = state { shown = page.items }
        let answers = sent.isEmpty && !isCoach ? Thread.openQuestionAbove(shown) : nil
        pending = Pending(text: text, at: firstTried ?? now(), files: sent)
        // One id for this message, kept from its first try: what tafs cloud has already it takes once, not twice.
        let messageID = messageID ?? UUID().uuidString
        pendingMessageID = messageID
        stopped = nil
        planNeeded = nil
        var mine = conversation
        // Where it goes is taken now, before any wait: a stream that can't open sends it plainly to the same
        // conversation, never to one opened meanwhile (`target` reads the screen).
        let target = self.target
        // A new conversation's first message: left before tafs cloud names it, its box waits under this send's key.
        let wasFresh = fresh
        takeBox()
        do {
            // An improvement's first message goes through tafs cloud, which adds the taf's
            // context; the conversation goes on as any other (the iPad's `deliverSetup`).
            // A trial's turn goes to the trial's own chat, then it's followed as any other.
            if trial {
                try await cloud.trialMessage(to: coach.id, text: text)
                guard mine == conversation else { return true }
                await follow(coach)
                return true
            }
            if isCoach, let taf = improving {
                let sent = try await cloud.improve(taf.id, text: text)
                guard mine == conversation else {
                    if wasFresh { nameLeft(mine, sent.session) }
                    return true
                }
                improving = nil
                pending?.id = sent.message?.id
                settle(sent.session)
                await follow(coach)
                return true
            }
            // A line under an open question goes plainly with it: the stream refuses one (`answers_not_streamed`).
            if answers == nil, let streamer, let request = cloud.streamRequest(text, to: coach.id, target: target, files: sent, clientMessageID: messageID) {
                var opened: AsyncThrowingStream<String, Error>?
                do {
                    opened = try await streamer.lines(request)
                } catch let refusal as CloudRefusal {
                    throw refusal
                } catch {
                    // The stream couldn't open. If tafs cloud has the message all the same, the
                    // thread is followed; only if it doesn't is the message sent plainly, below.
                    if let read = try? await readInOrder(coach), let page = read.page, mine == conversation, let tried = pending,
                       page.hasPersonsLast(tried.text, since: tried.at, files: tried.files.map(\.id)) {
                        // Drawn only if no newer read was drawn meanwhile; the message is found sent either way.
                        if newest(read.order) { show(coach, page) }
                        pending = nil
                        await follow(coach)
                        return true
                    }
                }
                if let opened {
                    // tafs cloud answered the stream route: it has the message. Whatever the
                    // stream does from here, the message is never sent again.
                    let started = mine
                    let task = Task { await self.stream(opened, coach, started) }
                    streaming = task
                    await task.value
                    return true
                }
            }
            let answer = try await cloud.send(text, to: coach.id, target: target, files: sent, clientMessageID: messageID, answers: answers)
            guard mine == conversation else {
                if wasFresh { nameLeft(mine, answer.session) }
                return true
            }
            settle(answer.session)
            if followNew(answer.session, newSession: answer.newSession, coach) { mine = conversation }
            pending?.id = answer.message?.id
            await follow(coach)
        } catch let refusal as CloudRefusal where refusal.needsConsent {
            // Not taken, and another conversation shown by now: the caller gives the words back to their own box.
            guard mine == conversation else { return false }
            live = nil
            consent = refusal.consent
            // With files, it goes back to the composer, to send once allowed.
            if !sent.isEmpty { pending = nil; return false }
        } catch {
            // Not taken, and another conversation shown by now: the caller gives the words back to their own box.
            guard mine == conversation else { return false }
            live = nil
            // Refused for want of a plan: tafs cloud's words become the prompt, and the person's words go back in the
            // box (with its files, back to the tray), never a Retry that would meet the same refusal (Android's #2193).
            if let needed = PlanPrompt.words(error, say: Words.app) {
                pending = nil
                planNeeded = needed
                if !sent.isEmpty { return false }
                // Back in the box, before anything typed since: nothing written is dropped.
                giveBack(text, to: boxKey)
                return true
            }
            if !sent.isEmpty {
                pending = nil
                fileNotice = Self.fileWhy(error)
                return false
            }
            pending?.failed = Self.why(error)
        }
        return true
    }

    /// Not now, on the no-plan prompt: it goes, and the words stay in the box.
    func dismissPlanPrompt() { planNeeded = nil }

    /// Draws the answer as its events come, then reads the thread, which has it whole. A
    /// stream that breaks, at any point, only ends the drawing: the thread has the rest.
    /// `ownsPending`: the stream is the answer to `pending`, the message being sent; a card's
    /// answer's run (`followAnswered`) isn't, and leaves a message being sent as it is.
    private func stream(_ lines: AsyncThrowingStream<String, Error>, _ coach: Coach, _ started: Int, ownsPending: Bool = true) async {
        var reader = EventReader()
        var answer = LiveAnswer()
        var mine = started
        live = answer
        do {
            for try await line in lines {
                // A new conversation since: this answer is the one before's, and tafs cloud keeps it. Only a new
                // conversation left before it was named reads on, for its chat's name, so its box goes there.
                if mine != conversation {
                    guard ownsPending, leftUnnamed(started) else { return }
                    if case .session(let session, _, _)? = reader.read(line) { nameLeft(started, session); return }
                    continue
                }
                guard let event = reader.read(line) else { continue }
                if case .session(let session, let newSession, let id) = event {
                    if followNew(session, newSession: newSession, coach) { mine = conversation } else { settle(session) }
                    if ownsPending { pending?.id = id }
                }
                if case .end(let words) = event {
                    stopped = words
                    break
                }
                if case .broke = event { break }
                if answer.take(event) {
                    await reload(coach)
                    guard mine == conversation else { return }
                }
                live = answer
            }
        } catch {}
        // A new conversation since: what follows the end is the new one's, never this answer's.
        guard mine == conversation else { return }
        streaming = nil
        live = nil
        await follow(coach)
        // A new conversation while this one was followed: its message is the new one's, as the
        // iPad's `followSetupStream` checks again after `loadSetupThread`.
        guard mine == conversation else { return }
        // The message was taken even if the thread didn't show it in time: it is not left
        // looking unsent, with a Retry that would send it again.
        if ownsPending, pending?.failed == nil { pending = nil }
    }

    /// A held call of this chat's taf was answered, wherever: its thread is read again and followed while the run goes on,
    /// as after any answer, since the reads after the last message had stopped (`follow`'s `followAtMost`).
    func heldAnswered() async {
        guard case .loaded(let shown, _) = state else { return }
        await follow(shown)
    }

    /// A call with this chat's taf ended: its thread is read again now, so what was said in the call is there as its window
    /// closes, as the iPhone's and Windows'.
    func callEnded() async {
        guard case .loaded(let shown, _) = state else { return }
        await reload(shown)
    }

    private func reload(_ coach: Coach) async {
        let mine = conversation
        guard let read = try? await readInOrder(coach), let page = read.page, mine == conversation, newest(read.order) else { return }
        show(coach, page)
        take(page)
    }

    // MARK: An app connected: the receipt, as the iPad's `ConnectApprovalSheet.receipt`

    /// The receipt of an app connected while Coach's chat was shown (`ConnectReceipt`), until
    /// Done; nil draws none.
    @Published private(set) var receipt: ConnectReceipt?
    /// The chat the page shown was read for: a page is compared only with the same chat's.
    private var pageChat: String?

    /// Shows a page read for the chat shown. A connection card it had without its connection
    /// made, marked made now, shows its receipt: on this Mac, that's where an app's sign-in
    /// finishes (`ConnectReceipt.made`). Coach's own chat only: a taf's connects nothing.
    private func show(_ coach: Coach, _ page: Thread.Page) {
        if isCoach, case .loaded(let shown, let before) = state, shown.id == coach.id, pageChat == chat,
           let made = ConnectReceipt.made(before: before, after: page) {
            receipt = made
        }
        pageChat = chat
        state = .loaded(coach, page)
        followUnfollowed(coach, page)
    }

    /// A read that finds a run at work in the chat shown that nothing here follows (a turn this Mac didn't start: a yes
    /// told to Coach by tafs cloud, or a message from the phone) follows it until it ends, as Android's `resumeChat`: without
    /// it the answer would show only when the chat was opened again. Never beside a message on its way, an answer being
    /// written or a follow already under way, which read for themselves.
    private func followUnfollowed(_ coach: Coach, _ page: Thread.Page) {
        guard followsRunsAtWork, page.working, !pickingUp, !followingNow, streaming == nil, !sending, live == nil, pending == nil else { return }
        // Marked before the task begins, since nothing else says a follow is under way until its stream opens: a second read
        // in between (the window in front, a version or a connection watched) would follow the same run twice.
        pickingUp = true
        // Its stream from the first event where tafs cloud names the run, as an answer this Mac started is followed
        // (`followAnswered`); else the thread is read until the run ends.
        let run = page.workingRun
        Task { @MainActor in
            if let run { await followAnswered(run, coach) } else { await follow(coach) }
            pickingUp = false
        }
    }

    /// A run at work that this Mac didn't start is being picked up (`followUnfollowed`), from before its task begins to its end.
    private(set) var pickingUp = false

    /// How often the chat shown is read again while it's on screen and the Mac is in front (Android's `OPEN_CHAT_LOOK_MS`),
    /// so a turn that starts after it was opened is seen within that time, then followed.
    static let openLook: UInt64 = 60_000_000_000

    /// Reads the chat shown again every `openLook` while the Mac is in front, for as long as the chat is on screen
    /// (`CoachView`'s task); nothing when something here already reads for itself (`readAgainIfIdle`).
    func lookWhileOpen(active: @escaping @MainActor () -> Bool) async {
        while !Task.isCancelled {
            guard (try? await Task.sleep(nanoseconds: Self.openLook)) != nil, !Task.isCancelled else { return }
            if active() { await readAgainIfIdle() }
        }
    }

    /// Done on the receipt, as the iPad's `finish`: it closes, and the chat stays as read.
    func closeReceipt() { receipt = nil }

    /// While Coach's chat waits on a connection (`ConnectReceipt.watches`), it is read again, backing off with jitter
    /// (`Backoff.connection`), at most `watchAtMost` times, so the sign-in made on the phone shows its receipt here. Only while Coach is on screen (`CoachView`'s task).
    static let watchAtMost = Backoff.connection.reads

    /// Whether Coach's own chat waits on a connection.
    var watchesConnection: Bool {
        guard isCoach, case .loaded(_, let page) = state else { return false }
        return ConnectReceipt.watches(page)
    }

    /// Reads the open chat again when the person comes back to it (the Mac comes forward, or its window becomes key), so
    /// what another device did meanwhile, an answer on the phone, shows at once. Only when nothing is on its way here:
    /// a message being sent, an answer being written or a run being followed has its own reads, and none is added.
    func readAgainIfIdle() async {
        guard !sending, live == nil, pending == nil, case .loaded(let coach, _) = state else { return }
        await reload(coach)
    }

    /// Reads the chat again while it waits on a connection. A message on its way, or an answer
    /// being written, has its own reads: none is added then.
    func watchConnection() async {
        for n in 0..<Self.watchAtMost {
            guard watchesConnection, !Task.isCancelled, (try? await sleep(Backoff.connection.wait(n))) != nil, !Task.isCancelled else { return }
            guard watchesConnection, !sending, live == nil, case .loaded(let coach, _) = state else { continue }
            await reload(coach)
        }
    }

    /// Whether the chat shows a taf's next version still being made (`Thread.Card.improvement` is `.preparing`): tafs cloud
    /// adds the version, or why none was made, to the card when it's done, and nothing tells this Mac, so without a read
    /// the card would say "Preparing the new version…" for good.
    var watchesVersion: Bool {
        guard case .loaded(_, let page) = state else { return false }
        return page.items.contains { item in
            if case .card(let card, _) = item { return card.isImprovement && card.improvement == .preparing }
            return false
        }
    }

    /// Reads the chat again while a new version is being made, backing off as for a connection, at most `watchAtMost`
    /// times, and only while the chat is on screen (`CoachView`'s task). A message on its way, or an answer being written,
    /// has its own reads: none is added then.
    func watchVersion() async {
        for n in 0..<Self.watchAtMost {
            guard watchesVersion, !Task.isCancelled, (try? await sleep(Backoff.connection.wait(n))) != nil, !Task.isCancelled else { return }
            guard watchesVersion, !sending, live == nil, case .loaded(let coach, _) = state else { continue }
            await reload(coach)
        }
    }

    /// Reads the thread again while an answer is owed. A newer send takes over the following.
    private func follow(_ coach: Coach) async {
        following += 1
        let mine = following
        followingNow = true
        defer { if mine == following { followingNow = false } }
        for n in 0..<Self.followAtMost {
            guard mine == following, let read = try? await readInOrder(coach), let page = read.page, mine == following else { return }
            // An older read drawn meanwhile isn't drawn over: the next read is.
            if newest(read.order) {
                show(coach, page)
                take(page)
            }
            if pending == nil, !page.working { return }
            guard (try? await sleep(Backoff.answer.wait(n))) != nil else { return }
        }
    }

    enum ReportOutcome: Equatable { case sent, already, failed(String) }

    /// Moves on when the person signs out, as the iPad's `accountGeneration`: an answer that
    /// comes after is the session before's.
    private(set) var accountGeneration = 0
    /// The session ended: what comes back for it is dropped, and the files picked or opened
    /// with it go, as the iPad's sign-out (`chatFiles = [:]`, `removeOpenedFiles`).
    func signedOut() {
        accountGeneration += 1
        // The phone asks this account made: their waits stop and their states go, so another account never sees them.
        startAsker = nil
        startAsk = nil
        askingPhone = false
        toolsAsker = nil
        toolsPhoneAsk = nil
        askingPhoneTools = false
        cardAskers = [:]
        grantPhoneAsks = [:]
        askingPhoneGrant = nil
        grants = []
        drafts = [:]
        unreadSince = [:]
        reaskDrafts = [:]
        kindPicks = [:]
        kindPreviews = [:]
        kindPickWhy = [:]
        profileWords = [:]
        coachTools = nil
        talksFirst = nil
        boxes = [:]
        trays = [:]
        waitingChats = [:]
        boxMoves = [:]
        sendingFrom = [:]
        freshSent = nil
        fileNotice = nil
        Self.removeOpenedFiles()
    }

    // MARK: Start, as the iPad's `startSetup`

    /// A start on its way: Start says "Starting…" and waits, as the iPad's `startingSetup`.
    @Published private(set) var startingSetup = false
    /// Why the last start didn't go, as the iPad's `setupError`.
    @Published private(set) var setupError: String?
    /// Whether this Mac is set up with planque for the account, as the iPad's `planqueReady`:
    /// for this session.
    private(set) var planqueReady = false

    /// Starts Coach, as the iPad's `startSetup` and Windows' `StartAsync` on its passkey route
    /// (`CoachStart.start`): Setup's draft approved by this Mac's security key through the PIN
    /// sheet (`sign`), planque, then the draft sent and claimed; then Coach's thread is read. Only
    /// Coach's own chat starts.
    @discardableResult
    func startSetup(account: AccountClient, approval: PasskeySession?, sign: @escaping (Data) async throws -> PasskeySession.Signed,
                    confirm: @escaping () async throws -> Void, enrol: @escaping (@escaping () -> Bool) async -> PlanqueEnrolment.Stop?,
                    words: Words) async -> Bool {
        guard isCoach, !startingSetup else { return false }
        startingSetup = true
        defer { startingSetup = false }
        let gen = accountGeneration
        let coach: Coach?
        if case .loaded(let known, _) = state { coach = known } else { coach = nil }
        let (outcome, ready) = await CoachStart.start(coach: coach, planqueReady: planqueReady, cloud: cloud, account: account, approval: approval,
                                                     sign: sign, confirm: confirm, enrol: enrol,
                                                     ended: { [weak self] in self?.accountGeneration != gen }, words: words)
        guard gen == accountGeneration else { return false }
        planqueReady = ready
        switch outcome {
        case .started:
            setupError = nil
            await load()
            return true
        case .firstStart:
            // tafs cloud's first start, signed once with Coach's tools: not on this Mac yet.
            setupError = words("approval.device_can_not_approve_approve")
            return false
        case .stopped(let why):
            if let why { setupError = why }
            return false
        }
    }

    /// Starts Coach as it talks first: tafs cloud's exact draft of Coach's agent alone, sent with this Mac's device
    /// key and no approval (`CoachStart.startTalksFirst`), then Coach's thread is read. Its Cards are asked for later, at the
    /// first approval, where approvals go.
    @discardableResult
    func startTalksFirst(account: AccountClient, words: Words) async -> Bool {
        guard isCoach, !startingSetup, let start = talksFirst else { return false }
        startingSetup = true
        defer { startingSetup = false }
        let gen = accountGeneration
        let outcome = await CoachStart.startTalksFirst(start, cloud: cloud, account: account,
                                                       ended: { [weak self] in self?.accountGeneration != gen }, words: words)
        guard gen == accountGeneration else { return false }
        switch outcome {
        case .started:
            setupError = nil
            talksFirst = nil
            await load()
            return true
        case .firstStart:
            return false
        case .stopped(let why):
            if let why { setupError = why }
            return false
        }
    }

    /// Asks the phone for Coach's start (3.1), on a Mac that can't approve: the first start's batch as tafs cloud wrote it,
    /// signed by this Mac's device key with nothing asked of the person. The phone draws it from its own read of the same start,
    /// adds the draft and signs the pair; this Mac only reads the ask (`PhoneAsk`), and Coach's thread once the phone has
    /// started it.
    func askPhoneToStart(account: AccountClient) async {
        guard toolsAsk != nil, startAsker?.waits != true, startAsk.map({ HeldAsk.asksAgain($0.shown) }) ?? true else { return }
        let gen = accountGeneration
        // tafs cloud's start is read again first, so the phone is asked for the batch it holds now; with Coach started
        // meanwhile, or no pair to ask for, nothing is asked.
        guard let calls = PhoneAsk.Calls.session(account, ask: { [weak self] in
            guard let self else { return nil }
            await self.load()
            guard gen == self.accountGeneration, self.state == .notStarted, let start = self.toolsAsk else { return nil }
            return Ask.coachTools(start)
        }) else { return }
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.accountGeneration == gen && self?.startAsker === made },
                             changed: { [weak self] in
                                 guard let self, let made, self.startAsker === made else { return }
                                 self.startAsk = made.state
                                 self.askingPhone = made.sending
                             }, state: startAsk)
        made = asker
        startAsker = asker
        // Approved on the phone: Coach is read again, its thread then shown here.
        if await asker.ask() == .approved { await load() }
    }

    /// Withdraws the open ask for Coach's start (Cancel): nothing was sent, and Start asks again.
    func cancelStartAsk(account: AccountClient) async {
        await startAsker?.cancel()
    }

    /// Asks the phone for Coach's tools step once Coach exists (3.1), on a Mac that can't give them: the step's batch as tafs
    /// cloud wrote it (`CoachTools.phoneAsk`: the pair's, or a lone batch with no Cards' draft), signed by this Mac's device key
    /// with nothing asked of the person. The phone draws it from its own read of the same step and gives it through its own
    /// Give; this Mac reads the ask (`PhoneAsk`), then the step again once the phone has given them.
    func askPhoneForTools(account: AccountClient) async {
        guard toolsAsker?.waits != true, toolsPhoneAsk.map({ HeldAsk.asksAgain($0.shown) }) ?? true else { return }
        let gen = accountGeneration
        // The step is read again first, so the phone is asked for the batch tafs cloud holds now; with the tools given
        // meanwhile, or nothing this Mac may ask for, nothing is asked.
        guard let calls = PhoneAsk.Calls.session(account, ask: { [weak self] in
            guard let self else { return nil }
            await self.load()
            guard gen == self.accountGeneration, case .loaded = self.state else { return nil }
            return self.coachTools?.phoneAsk
        }) else { return }
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.accountGeneration == gen && self?.toolsAsker === made },
                             changed: { [weak self] in
                                 guard let self, let made, self.toolsAsker === made else { return }
                                 self.toolsPhoneAsk = made.state
                                 self.askingPhoneTools = made.sending
                             }, state: toolsPhoneAsk)
        made = asker
        toolsAsker = asker
        // Given on the phone: Coach's step is read again.
        if await asker.ask() == .approved { await load() }
    }

    /// Withdraws the open ask for Coach's tools (Cancel): only KIFF's word ends it, and Give asks again.
    func cancelToolsAsk(account: AccountClient) async {
        await toolsAsker?.cancel()
    }

    /// The ask for a connection card's approve at planque (3.1): a card waiting for the person, not replaced, whose grant
    /// planque listed with its digest matching what it covers, on this session's own account. Hashes only, as the approve
    /// body this card shows; for a grant with a profile, the profile's own hash (KIFF's words for it are the phone's to read
    /// and sign). Never a card that also carries the taf's Card (`draft`): the phone would approve the connection while the
    /// Card's confirm stayed unsigned, as Windows and Linux. Nil: nothing to ask.
    func grantPhoneAsk(_ card: Thread.Card, tenant: String) -> Ask? {
        // An approval, or a sign-in card (the phone that approves it opens the app's own page and finishes there, the shared
        // table's C16).
        guard SetupApproval.grantAskable(card, grant: grant(for: card), replaced: replaced(card)), let grant = grant(for: card),
              let digest = grant.digest else { return nil }
        guard let profile = grant.profile else { return Ask.planqueGrant(grant.id, tenant: tenant, ownTenant: tenant, digest: digest) }
        guard let hash = try? ProfileWords.digest(profile, sha256: PasskeyCrypto.sha256) else { return nil }
        return Ask.planqueGrant(grant.id, tenant: tenant, ownTenant: tenant, digest: digest, profile: Ask.GrantProfile(profileSHA256: hash))
    }

    /// Asks the phone to approve this card's connection (3.1): the phone reads the grant itself and signs planque's digest
    /// from its own read; this Mac only waits. Read again first, so a grant that changed is asked as it is now.
    func askPhoneForGrant(_ card: Thread.Card, account: AccountClient) async {
        let key = card.key
        guard askingPhoneGrant == nil, grantPhoneAsks[key].map({ HeldAsk.asksAgain($0.shown) }) ?? true else { return }
        let gen = accountGeneration
        let outcome = await askOnCard(key, account: account) { [weak self] in
            guard let self else { return nil }
            await self.load()
            guard gen == self.accountGeneration, case .loaded(_, let page) = self.state, let now = page.cards.first(where: { $0.key == key })
            else { return nil }
            return self.grantPhoneAsk(now, tenant: account.session.tenant)
        }
        // KIFF says `done` once the phone's signature checks, before planque runs the approve. So the ask's own line says only
        // that the phone approved it ("Approved on {device}"), and the card itself follows planque: Coach's chat and planque's
        // grants are read again, the card shows what planque recorded, and one still waiting (the approve didn't land) offers
        // Approve again.
        guard outcome == .approved, gen == accountGeneration else { return }
        await load()
        settleCardAsk(key)
    }

    /// Withdraws a card's open ask (Cancel): nothing was approved, and the card asks again.
    func cancelGrantAsk(_ card: Thread.Card, account: AccountClient) async {
        await cardAskers[card.key]?.cancel()
    }

    /// One ask of the phone from an approval card, its state drawn there (`grantPhoneAsks`) while it waits. A card with an
    /// ask that waits sends nothing more.
    private func askOnCard(_ key: String, account: AccountClient, _ ask: @escaping @MainActor () async -> Ask?) async -> PhoneAsk.Outcome {
        guard cardAskers[key]?.waits != true, let calls = PhoneAsk.Calls.session(account, ask: ask) else { return .stopped }
        let gen = accountGeneration
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.accountGeneration == gen && self?.cardAskers[key] === made },
                             changed: { [weak self] in
                                 guard let self, let made, self.cardAskers[key] === made else { return }
                                 self.grantPhoneAsks[key] = made.state
                                 if made.sending { self.askingPhoneGrant = key } else if self.askingPhoneGrant == key { self.askingPhoneGrant = nil }
                             }, state: grantPhoneAsks[key])
        made = asker
        cardAskers[key] = asker
        return await asker.ask()
    }

    /// An approved ask's line goes from a card that still waits on the person, so it can be asked again; one answered keeps it.
    private func settleCardAsk(_ key: String) {
        guard case .loaded(_, let page) = state else { return }
        if page.cards.first(where: { $0.key == key })?.waitsForPerson != false {
            cardAskers[key] = nil
            grantPhoneAsks[key] = nil
        }
    }

    /// While Coach isn't there and this Mac can't start it, Coach is started on a device that can
    /// (the phone): Setup is read again until it's there, then its thread shows here. Only reads.
    /// It backs off with jitter and stops after `Backoff.start.reads` (about an hour), so a Mac left open doesn't read
    /// forever (tafs docs/scale.md); the screen's next open reads it again.
    func followStart() async {
        let gen = accountGeneration
        for n in 0..<Backoff.start.reads {
            guard state == .notStarted, gen == accountGeneration, !Task.isCancelled else { return }
            do { try await sleep(Backoff.start.wait(n)) } catch { return }
            guard gen == accountGeneration, !Task.isCancelled else { return }
            await load()
        }
    }

    /// Reports an answer in this chat to tafs cloud, with its chat's session, as the iPad's
    /// `reportAnswer`: tafs cloud's words when it refuses with some; a gone answer says so; any
    /// other failure is the app's own line, since tafs cloud's codes are for developers.
    func report(_ message: Thread.Message, reason: AnswerReport.Reason, note: String) async -> ReportOutcome {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard case .loaded(let coach, _) = state, let id = message.id else { return .failed(Words.app("report.cant_from_here")) }
        let gen = accountGeneration
        do {
            let kept = try await cloud.report(id, of: coach.id, reason: reason, note: note.isEmpty ? nil : note, session: message.session)
            // Signed out while it went: what tafs cloud answered is the session before's.
            guard gen == accountGeneration else { return .failed(Words.app("common.you_signed_out")) }
            return kept.new ? .sent : .already
        } catch let refusal as CloudRefusal where refusal.words != nil {
            return .failed(refusal.words!)
        } catch let refusal as CloudRefusal where refusal.status == 404 {
            return .failed(Words.app("needs_you.answer_gone"))
        } catch {
            return .failed(Words.app("kiff.did_not_reach_kiff_try"))
        }
    }

    /// tafs cloud's words for a refusal, as the iPad's `CloudError`; else the network's own words.
    static func why(_ error: Error) -> String { NeedsYouModel.why(error) }

    func load() async {
        watchInternet()
        do {
            let found: Coach?
            if let fixed {
                found = fixed
            } else {
                // Coach's tools come with the same read, as the iPad's `setupRead`'s `tools`.
                let (setup, tools, start) = try await cloud.coachToolsAndStart()
                found = setup
                coachTools = tools
                talksFirst = start?.talksFirstStartable == true ? start : nil
                toolsAsk = start.flatMap { Ask.coachTools($0) == nil ? nil : $0 }
            }
            guard let coach = found else { state = .notStarted; return }
            // Coach opens on its newest chat, as the iPad's `loadSetupThread`; without the list,
            // or with none yet, the thread reads as before.
            let mine = conversation
            if isCoach, chat == nil, !fresh, let chats = try? await cloud.chats(of: coach.id), mine == conversation,
               let newest = chats.max(by: { $0.updated < $1.updated }) {
                // A chat set aside here is never the one Coach goes on in: a new conversation
                // instead, as the iPad's `loadSetupThread` (AppModel.swift:8036-8037).
                if setAsideChats.contains(newest.session) {
                    newWhenRead = true
                } else {
                    chat = newest.session
                    // What was typed before the newest was known is that chat's.
                    moveBox(from: "latest", to: boxKey)
                }
            }
            guard mine == conversation else { return }
            let read = try await readInOrder(coach)
            if newest(read.order) { show(coach, read.page ?? .empty) }
            // Words handed over before Coach was read wait in the box it had then: they're the new conversation's.
            let handed = boxKey
            if let taf = improveWhenRead {
                improveWhenRead = nil
                improve(taf)
                // From wherever leaving the first box put them.
                moveBox(from: currentBox(handed), to: boxKey)
            } else if newWhenRead {
                newWhenRead = false
                newChat()
                moveBox(from: currentBox(handed), to: boxKey)
            }
        } catch {
            state = .unread(why: NeedsYouModel.why(error))
        }
    }
}

/// Coach's chat: read it, and write to Coach. Answering its cards arrives in its own pull
/// request.
struct CoachView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    /// The internet, for the quiet line above the box without it (`Internet`, design/no-internet-mockup).
    @ObservedObject private var internet = Internet.shared
    var canApprove = false
    /// Whether an approval can be signed on this Mac. Approve comes with approvals (#16): turn
    /// this on only with its button, never alone.
    /// Opens a hand-over's taf, by its KIFF agent.
    var openTaf: (String?) -> Void = { _ in }
    /// The KIFF agents of the tafs listed: a hand-over shows its button once its taf is one.
    var listed: Set<String> = []
    /// How many tafs the account has, as the iPad's `model.tafs.count`: its empty chat draws
    /// board 7 with none or one (`ArtBoard.coach`).
    var tafCount = 0
    /// Whether this person manages the account's Cards (KIFF's `cards.manage`): the connect
    /// receipt draws Disconnect only then, as the iPad's.
    var managesCards = true
    /// Opens Plan & usage, for a hand-over whose taf needs a plan.
    var openUsage: () -> Void = {}
    /// Whether this person may use Coach, as the iPad's `mayUseCoach`: only then are its cards
    /// answered here.
    var mayUseCoach = false
    /// Starts Coach for the account, on a Mac that may (`CoachStart.mayStart`: its security key
    /// approves); nil on one that can't approve, which says so and follows the start made on the
    /// phone.
    var start: (() async -> Void)? = nil
    /// Asks the phone for Coach's start (`CoachModel.askPhoneToStart`), on a Mac that can't start it but asks its phone;
    /// nil draws the line for a device that can't approve.
    var askPhone: (() async -> Void)? = nil
    /// Withdraws that ask.
    var cancelAskPhone: (() async -> Void)? = nil
    /// Asks the phone for Coach's tools step once Coach exists (3.1); nil draws where to give them.
    var askPhoneTools: (() async -> Void)? = nil
    var cancelAskPhoneTools: (() async -> Void)? = nil
    /// Asks the phone for a connection card's approve (3.1), with this session's account: nil where this Mac doesn't ask.
    var askPhoneGrant: ((Thread.Card) async -> Void)? = nil
    var cancelAskPhoneGrant: ((Thread.Card) async -> Void)? = nil
    /// Asks the phone for an approval card's own Card (`CoachModel.approveCardOnPhone`), where this Mac can't sign it: nil
    /// where this Mac doesn't ask. Cancelled as a connection's ask is (`cancelAskPhoneGrant`).
    var askPhoneCard: ((Thread.Card) async -> Void)? = nil
    /// Adds this Mac with a phone, from a card there's no phone to approve for yet: Coach closes so that page is seen.
    var addPhone: (() -> Void)? = nil
    /// This session's account, for the ask's own-account check.
    var askTenant: String? = nil
    /// Closes Coach, back to the screen it opened over, as the iPad's Coach mode's Back; nil
    /// draws no Back.
    var close: (() -> Void)? = nil
    /// Coach's own screen has its name at the top and its wash; a taf's chat sits in its page.
    var embedded = false
    /// The account's time zone: a chat's days and times are the account's, as on the iPad and Linux, never this Mac's.
    var timeZone: String? = nil
    /// Coach over the screen fills the window while this is on, as the iPad's ⤢; nil draws no ⤢.
    var fullScreen: Binding<Bool>? = nil
    /// The tafs listed, for the taf a new version's card is about (`Thread.Card.improvedTaf`).
    var tafs: [Home.Taf] = []
    /// Whether this person manages a taf, by its tafs cloud id: a drafted door's Approve is drawn only then.
    var managesTaf: (String) -> Bool = { _ in false }
    /// Opens a taf's Setup › Starts when, by its tafs cloud id: a phone line card's button. Nil draws it without one.
    var openTafSetup: ((String) -> Void)? = nil
    /// Whether the tafs list has been read: an `ask_taf` card for a taf it doesn't hold says it's gone only then.
    var tafsRead = false
    /// `ask_taf`'s button: the taf's own chat, by its id at tafs cloud, with Coach's handed words in its box, for the card by
    /// its id. Nil where nothing opens a taf.
    var openTafChat: ((_ taf: String, _ words: String, _ card: String) -> Void)? = nil
    /// Whether this person may use a taf, by its tafs cloud id: an `ask_taf` card hands into its chat only then.
    var usesTaf: (String) -> Bool = { _ in false }
    /// A taf's versions, by its tafs cloud id, for a new version's See version; nil opens none.
    var versions: ((String) -> TafPagesModel?)? = nil
    /// A taf's page, by its tafs cloud id, that installs versions with this Mac's key: a dial draft's Make it live. Nil
    /// skips dial drafts, as before.
    var tafPages: ((String) -> TafPagesModel)? = nil
    /// The Versions sheet a new version's card opened.
    @State private var versionsShown: CoachVersions?
    /// A case the running list opened, drawn whole as its record (read only).
    @State private var handledCase: DoorCase?
    /// The running list's full page, open for this taf.
    @State private var handlingPage: HandlingPageShown?
    struct HandlingPageShown: Identifiable { let taf: String; var id: String { taf } }

    /// Opens a case of the running list, from the chat's block or its full page: its record, read only; why when it can't.
    private func openHandledCase(taf: String, id: String) {
        Task {
            do {
                handledCase = try await model.doorCase(taf: taf, case: id)
                handledError = nil
            } catch is CancellationError {
            } catch {
                handledError = NeedsYouModel.why(error)
            }
        }
    }
    /// Why the case a running-list row named couldn't be read, as Doors says it (`NeedsYouModel.why`); nil once one opens.
    @State private var handledError: String?
    /// The answered approvals opened again from their folded line, by card key.
    @State private var opened: Set<String> = []
    /// The answers whose work is unfolded, and the plan.
    @State private var unfolded: Set<Int> = []
    /// The answer being reported, in its sheet.
    @State private var reporting: ReportedAnswer?
    /// The chat box's width, for the height its words take (`ComposerText.height`).
    @State private var composerWidth: CGFloat = 0
    /// A link tapped in an answer, asking before it opens.
    @State private var linkAsked: LinkAsk?
    /// The system's opener, read outside the answers' own (which only asks): what Open uses, to the browser.
    @Environment(\.openURL) private var systemOpen
    /// Previous conversations is open.
    @State private var showingChats = false
    /// Speaking a message instead of typing it, into this chat's box (`MicButton`).
    /// The signed-in app's one dictation, as the iPad's `model.dictation`; nil draws no mic.
    var dictation: Dictation? = nil
    /// The words the person is likely to say, so dictation spells them right (`Dictating.hints`).
    var hints: [String] = []
    /// In a taf's chat, Ask Coach on its `ask_coach` cards: Coach on the taf with the card's words
    /// in its box, nothing sent, as the iPad's `askCoachAbout`. Nil for someone who may not, who
    /// reads the card alone.
    var askCoach: ((String) -> Void)? = nil
    /// In a taf's page, its chat scrolled a step down (true) or up (false): the page folds its header line,
    /// as the iPad's `TafChatView(onScroll:)`. Nil reads nothing.
    var onScroll: ((Bool) -> Void)? = nil
    /// In a taf's chat, what it draws besides tafs cloud's thread, as the iPad's `chatItems`: its Record outcomes and
    /// its door's knocks by time, and KIFF's held calls where the taf made them. Nil in Coach's own chat.
    var extras: TafChatExtras? = nil
    /// Talk with this chat's taf, beside the microphone (a taf's chat only, never Coach's).
    var talk: TalkTarget? = nil
    /// The room under a taf's chat's last message for Talk floating over it (the mockup's 72 px); none on Coach's.
    var talkRoom: CGFloat { talk != nil && !model.isCoach ? CoachView.talkRoom : 0 }
    static let talkRoom: CGFloat = 72
    @State private var scrollFold = ScrollFold()
    /// Whether the thread follows what arrives, and its ↓ (the iPad's `atBottom`, `following`, `unseen`).
    @State private var follow = ChatFollow()
    /// The last call end this chat landed for (`CallLanding`).
    @State private var landedCall: Int?
    /// The open call's last send this chat read its thread again for (`VoiceCalls.sent`).
    @State private var readSend: Int?
    /// The thread's visible height, for where its end sits.
    @State private var threadHeight: CGFloat = 0
    /// A point taken from the chat's height for a moment, when what can make a card taller changes (`cardsShape`). On macOS 12
    /// the chat's scroll kept the height it measured before a card grew, so a card's Approve, come once its connection was
    /// read, lay past the end it could scroll to; the window made a point taller brought it into reach (docs/approvals.md).
    @State private var measureAgain: CGFloat = 0
    @State private var planOpen = false
    /// Coach's width, for "Taking shape" beside its conversation at 780 or wider.
    @State private var width: CGFloat = 0

    /// "Taking shape" shows beside the conversation, as the iPad's `shaping`: Coach's own screen,
    /// read, at least 780 across (dragged wide, or ⤢), while planque can be read for its tools
    /// (`readsPlanque`). The plan then shows there, not in the chat.
    private var shaping: Bool {
        guard !embedded, model.readsPlanque, case .loaded = model.state else { return false }
        return SetupShape.shows(width: Double(width), coach: model.isCoach)
    }

    var body: some View {
        HStack(spacing: 0) {
            chat
            if shaping, let shape = model.shape(words) {
                Rectangle().fill(Theme.line).frame(width: 1)
                SetupShapePanel(shape: shape).frame(width: CGFloat(SetupShape.width))
            }
        }
        .background(GeometryReader { space in Color.clear.preference(key: CoachWidth.self, value: space.size.width) })
        .onPreferenceChange(CoachWidth.self) { width = $0 }
        // What Coach's cards name, read as they change: planque's grants and KIFF's drafts.
        .task(id: model.named) { await model.readNamed() }
    }

    /// The conversation, with its title row above and its message box below: below it, not an inset over it. On macOS 12
    /// a scroll to the end ignores a bottom inset, so a box laid over the conversation hid its newest lines and Talk's room.
    private var chat: some View {
        VStack(spacing: 0) {
        // The call made small: its bar over this chat, under the taf's name, while the call to this taf goes on.
        if let talk, !model.isCoach { VoiceCallBar(voice: talk.voice, cloudID: talk.cloudID) }
        Group {
            // A taf's chat with nothing in it yet is its empty thread, never Coach mode's start.
            if model.isEmpty, !embedded {
                // Coach mode's start, centred in the height, as the iPad's.
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: 18)
                    intro
                    Spacer(minLength: 18)
                }
                .padding(.horizontal, Look.inset)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                thread
            }
        }
        .background(embedded ? Theme.background : Theme.coachWash)
        // The screen's name sits small and centred on the background's own colour, as on the iPad.
        .safeAreaInset(edge: .top, spacing: 0) {
            if !embedded {
                VStack(spacing: 0) {
                    header
                        .background(Theme.background)
                    // Coach's tools still to give, one line above the conversation, as the iPad's `CoachToolsRow`.
                    if model.isCoach, let tools = model.coachTools, tools.showsRow {
                        CoachToolsRow(tools: tools, phone: askPhoneTools.map { send in
                            CoachToolsSheet.Phone(model: model, send: send, cancel: { await cancelAskPhoneTools?() })
                        })
                    }
                }
            }
        }
        // Talk floats over the chat's foot, above the box, as the shared voice mockup's chat frames: no band of its own, and
        // the chat scrolls under it (`talkRoom`).
        .overlay(alignment: .bottomTrailing) {
            if let talk, !model.isCoach { TalkSlot(target: talk).padding(.trailing, 14).padding(.bottom, 8) }
        }
        composer
        }
        .task { await model.load() }
        .sheet(item: Binding(get: { model.consent }, set: { if $0 == nil { model.declineAI() } })) { consent in
            consentSheet(consent)
        }
        .sheet(item: $reporting) { ReportAnswerSheet(model: model, answer: $0).environment(\.words, words) }
        .alert(linkAsked.map { ChatLink.confirm($0.ask, taf: model.tafName, live: $0.live, words: words).title } ?? "",
               isPresented: Binding(get: { linkAsked != nil }, set: { if !$0 { linkAsked = nil } }), presenting: linkAsked) { asked in
            // Open only for a clean https address, and it opens exactly that address in the system browser.
            if case .open(let url, _) = asked.ask {
                Button(words.line("chat.link_confirm_open")) { systemOpen(url) }
            }
            Button(words.line("common.cancel"), role: .cancel) {}
        } message: { asked in
            Text(verbatim: ChatLink.confirm(asked.ask, taf: model.tafName, live: asked.live, words: words).message)
        }
        // An app connected while Coach is shown: its receipt, as the iPad's (docs/connections.md › The receipt).
        .sheet(item: Binding(get: { model.receipt }, set: { if $0 == nil { model.closeReceipt() } })) { receipt in
            ConnectReceiptSheet(receipt: receipt, managesCards: managesCards, done: { model.closeReceipt() }).environment(\.words, words)
        }
        // Coach's chat is read again while a connection waits, so its sign-in's end is seen here.
        .task(id: model.watchesConnection) { if model.watchesConnection { await model.watchConnection() } }
        // A new version being made is read again until tafs cloud says it is made, or why not.
        .task(id: model.watchesVersion) { if model.watchesVersion { await model.watchVersion() } }
        // The chat shown is looked at once a minute while the Mac is in front, so a turn it didn't start is seen, then followed.
        .task { await model.lookWhileOpen(active: { NSApp.isActive }) }
        // Back at the Mac: what another device did to this chat meanwhile shows at once.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.readAgainIfIdle() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await model.readAgainIfIdle() }
        }
        .onChange(of: model.chatsAsked) { asked in
            if asked, model.takeChatsAsked() { showingChats = true }
        }
        // Asked before this view was on screen (Coach's panel opened in the same moment): opened as it appears.
        .onAppear { if model.takeChatsAsked() { showingChats = true } }
        .sheet(isPresented: $showingChats) {
            CoachChatsSheet(model: model, watch: model.watchDays()) { session in
                showingChats = false
                Task { await model.open(chat: session) }
            }
            .environment(\.words, words)
        }
    }

    /// Coach's title row, as the iPad's Coach mode: ⤢ and Back on the left, Back closing Coach (Esc
    /// too), and on the right New conversation (the pencil) and the conversations' menu with
    /// Previous conversations (`CoachMode.swift:13-31`, `SetupChatView.swift:105-110`).
    private var header: some View {
        HStack(spacing: 14) {
            // ⤢ first, then Back, as the iPad's Coach mode orders them (`CoachMode.swift:13-31`).
            if let fullScreen { fullScreenButton(fullScreen) }
            if let close {
                Button(action: close) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.backward").font(.system(size: 13, weight: .semibold))
                        Text(words.line("common.back")).font(.system(size: 14))
                    }
                    .foregroundColor(Theme.coach).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.cancelAction)
                .accessibilityLabel(words.line("common.back"))
            }
            Spacer(minLength: 0)
            // New conversation, as the iPad's `newConversation`: an empty chat is already one.
            Button { if !model.chatIsEmpty { model.newChat() } } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.line("coach.new_conversation"))
            Menu {
                Button(words.line("coach.chats.previous")) { showingChats = true }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(words.line("coach.conversations"))
        }
        .padding(.horizontal, Look.inset)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        // The screen's name, centred over the row whatever its ends hold.
        .overlay {
            Text(words.line("coach.title")).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        }
    }

    /// ⤢, as the iPad's (CoachMode.swift:19-26): Coach fills the window, and goes back to the
    /// width it had.
    private func fullScreenButton(_ full: Binding<Bool>) -> some View {
        Button { full.wrappedValue.toggle() } label: {
            Image(systemName: full.wrappedValue ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.coach)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(words.line(full.wrappedValue ? "coach.back_width" : "coach.full_screen"))
    }

    /// A new version's card, with See version opening that taf's Versions here.
    private func improvement(_ card: Thread.Card) -> some View {
        let taf = card.improvedTaf(in: tafs)
        let make = versions
        var open: ((Home.Taf) -> Void)?
        if let make, taf?.tafID != nil {
            open = { chosen in
                if let id = chosen.tafID, let model = make(id) { versionsShown = CoachVersions(model: model) }
            }
        }
        return ImprovementCard(card: card, taf: taf, openVersions: open)
    }

    /// What arriving in the thread means: a new item, the live answer growing, a step starting or stopping.
    private var arrivals: [Int] {
        guard case .loaded(_, let page) = model.state else { return [] }
        return [page.items.count, page.working ? 1 : 0, model.pending == nil ? 0 : 1, model.live?.text.count ?? -1,
                model.live?.steps.count ?? -1, extras?.extras.count ?? 0]
    }

    private static let threadEnd = "thread-end"

    /// What can make a card taller, or the row above the chat, after the chat was drawn: each card as it's drawn (read or being
    /// read, askable of the phone, answered), the asks to the phone, and Coach's tools row. Taken from what a card is drawn
    /// from, and not from its sources one by one, so the next reason a card waits (a grant, a draft, tafs cloud's mark with the
    /// thread) is in it by itself.
    private var cardsShape: CardsShape { Self.cardsShape(model) }

    @MainActor static func cardsShape(_ model: CoachModel) -> CardsShape {
        var cards: [CardsShape.Card] = []
        if case .loaded(_, let page) = model.state {
            cards = page.cards.map { CardsShape.Card(key: $0.key, read: model.cardRead($0), askable: model.cardPhoneAskable($0),
                                                     answered: $0.answerState) }
        }
        return CardsShape(cards: cards, asks: model.grantPhoneAsks.keys.sorted(), tools: model.coachTools?.showsRow ?? false)
    }

    struct CardsShape: Equatable {
        struct Card: Equatable {
            let key: String
            let read: ApprovalLines.CardRead
            let askable: Bool
            let answered: String?
        }
        let cards: [Card]
        let asks: [String]
        let tools: Bool
    }

    /// How the latest run came to an end, when it wrote no answer, in tafs cloud's words: that it failed (its notes are no
    /// answer, so this line is all there is), or how it ended when a call didn't go through.
    @ViewBuilder private func runEnd(_ page: Thread.Page) -> some View {
        if let failed = page.failed {
            Text(verbatim: failed.words).font(.system(size: 13)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("chat.failed")
        } else if let ended = page.ended {
            Text(verbatim: ended.words).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("chat.ended")
        }
    }

    private var thread: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                switch model.state {
                case .loading:
                    ProgressView().controlSize(.small)
                case .notStarted:
                    // Coach's own screen shows its start instead; a taf's chat is never unstarted.
                    EmptyView()
                case .unread(let why):
                    Text(words.line("coach.conversation_not_loaded", ["why": why])).font(.system(size: 14)).foregroundColor(Theme.no)
                    Button(words.line("common.try_again")) { Task { await model.load() } }
                case .loaded(let chat, let page):
                    // The running list's one line, tafs cloud's words whole: it opens the full page, grouped and paged.
                    if let count = page.handlingCount, count.open > 0, let line = count.line {
                        HandlingLine(line: line) { handlingPage = HandlingPageShown(taf: chat.id) }
                    }
                    // A case opened from the full page that couldn't be read says why, under the line it was opened from.
                    if let handledError {
                        Text(verbatim: handledError).font(.system(size: 12)).foregroundColor(Theme.no)
                            .accessibilityIdentifier("handling.error")
                    }
                    // A taf's chat places its Record outcomes and its door's knocks among the thread's items by time,
                    // as the iPad's `chatItems`; Coach's own chat has none.
                    let extras = self.extras?.extras ?? []
                    ForEach(Array(TafChatTimeline.placed(items: page.items.map(\.at), extras: extras.map(\.at)).enumerated()), id: \.offset) { _, slot in
                        switch slot {
                        case .item(let index):
                            // A header where a day starts, as the iPad's `ChatDayHeader`: Today, Yesterday, then the date.
                            if page.startsDay(at: index, calendar: AccountTime(timeZone).calendar, shown: { !Self.hidden($0, in: page) }), let at = page.items[index].at {
                                Text(verbatim: ChatDay.heading(at, words: words, calendar: AccountTime(timeZone).calendar)).font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.dim).frame(maxWidth: .infinity).padding(.top, 6)
                                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("chat.day")
                            }
                            // An answer to a card shown here reads once, on the card's folded line.
                            if !Self.hidden(page.items[index], in: page) {
                                self.item(page.items[index])
                                // The small time under a message, on its side, as the iPad's `ChatSentTime`.
                                if case .message(let message, _) = page.items[index], !message.isNote, let at = message.at {
                                    Text(verbatim: ChatDay.time(at, words: words, zone: AccountTime(timeZone).zone)).font(.system(size: 11).monospacedDigit())
                                        .foregroundColor(Theme.dim)
                                        .frame(maxWidth: .infinity, alignment: message.fromPerson || message.from == "said" ? .trailing : .leading)
                                        .accessibilityIdentifier("chat.time")
                                }
                            }
                        case .extra(let index):
                            extras[index].view
                        }
                    }
                    outgoing
                    if let live = model.live { writing(live) }
                    if let stopped = model.stopped {
                        Text(verbatim: stopped).font(.system(size: 13)).foregroundColor(Theme.no)
                    }
                    // How the latest run ended, when it wrote no answer and a call didn't go through: tafs cloud's words.
                    if model.live == nil, model.pending == nil { runEnd(page) }
                    if page.working, model.live == nil {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(words.line("chat.working")).font(.system(size: 13)).foregroundColor(Theme.soft)
                        }
                    }
                    // What the person wrote while the taf worked, as tafs cloud keeps it (Tafs Live), and why a message
                    // written then wasn't kept. One group, so the column holds no more views than Swift 5.7 allows.
                    Group {
                        if let steering = page.steering { SteeringLines(steering: steering, taf: model.tafName, retry: { text in
                            Task { await model.sendAgain(text) }
                        }) }
                        if let notice = model.steerNotice {
                            Text(verbatim: notice).font(.system(size: 13)).foregroundColor(Theme.no)
                                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("chat.steer-notice")
                        }
                    }
                    // A past chat that couldn't be reopened: what was shown stays, as the iPad's.
                    if let why = model.notReopened, let chat = model.chat {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(words.line("coach.conversation_not_loaded", ["why": why])).font(.system(size: 14)).foregroundColor(Theme.no)
                            Button(words.line("common.try_again")) { Task { await model.open(chat: chat) } }
                        }
                    }
                }
                // Talk's room, above the end the chat scrolls to: at its newest, the last message ends above Talk, and only
                // scrolled up does text pass under it (the shared voice mockup's "After the call").
                Color.clear.frame(height: talkRoom)
                // The thread's end: where the ↓ goes, and whether it shows.
                Color.clear.frame(height: 1).id(Self.threadEnd)
                    .background(GeometryReader { end in
                        Color.clear.preference(key: ThreadFoot.self, value: end.frame(in: .named(ThreadTop.space)).maxY)
                    })
            }
            .padding(.horizontal, Look.inset).padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(GeometryReader { drawn in
                Color.clear.preference(key: ThreadTop.self, value: drawn.frame(in: .named(ThreadTop.space)).minY)
            })
        }
        // The chat measured again when a card can have grown: its height a point less for a moment, as a window resized.
        .padding(.bottom, measureAgain)
        .onChange(of: cardsShape) { _ in
            measureAgain = 1
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                measureAgain = 0
                // A card just followed in that grew (its Approve, once its connection is read) is followed to its end.
                if follow.grew() { proxy.scrollTo(Self.threadEnd, anchor: .bottom) }
            }
        }
        .coordinateSpace(name: ThreadTop.space)
        .background(GeometryReader { shown in Color.clear.preference(key: ThreadHeight.self, value: shown.size.height) })
        .onPreferenceChange(ThreadHeight.self) { threadHeight = $0 }
        .onPreferenceChange(ThreadFoot.self) { follow.scrolled(foot: Double($0), height: Double(threadHeight)) }
        .onPreferenceChange(ThreadTop.self) { top in
            follow.moved(top: Double(top))
            guard let onScroll, let down = scrollFold.moved(to: top) else { return }
            onScroll(down)
        }
        // What arrives is followed while the end shows; read back up, nothing moves and the ↓ gets its dot.
        .onChange(of: arrivals) { _ in
            if follow.arrived() { proxy.scrollTo(Self.threadEnd, anchor: .bottom) }
        }
        // A call with this chat's taf that ends lands the chat at its newest message, read again (docs/voice.md): the
        // words of the call are this chat's messages, and the voice says the rest is in the chat.
        // Each message the open call sends this chat's taf: the thread is read again, so the call's words and the run they
        // start show under the call bar as they come, and the chat follows them while its end shows.
        .onReceive(talk?.voice.$sent.eraseToAnyPublisher() ?? Just(nil).eraseToAnyPublisher()) { sent in
            guard CallLanding.lands(sent, chat: talk?.cloudID, landed: readSend) else { return }
            readSend = sent?.count
            Task { await model.callEnded() }
        }
        .onReceive(talk?.voice.$ended.eraseToAnyPublisher() ?? Just(nil).eraseToAnyPublisher()) { ended in
            guard CallLanding.lands(ended, chat: talk?.cloudID, landed: landedCall) else { return }
            landedCall = ended?.count
            follow.jumped()
            Task {
                await model.callEnded()
                proxy.scrollTo(Self.threadEnd, anchor: .bottom)
            }
        }
        .overlay(alignment: .bottom) {
            if follow.showsJump {
                Button {
                    follow.jumped()
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(Self.threadEnd, anchor: .bottom) }
                } label: {
                    Image(systemName: "arrow.down")
                        .font(.system(size: 14, weight: .bold)).foregroundColor(Theme.ink)
                        .frame(width: 36, height: 36)
                        .background(Theme.panel)
                        .overlay(Circle().stroke(Theme.line))
                        .clipShape(Circle())
                        .shadow(color: Theme.ink.opacity(0.12), radius: 6, y: 2)
                        // Something arrived below while they read back.
                        .overlay(alignment: .topTrailing) {
                            if follow.unseen { Circle().fill(Theme.amber).frame(width: 10, height: 10).offset(x: 1, y: -1) }
                        }
                }
                .buttonStyle(.plain)
                .help(words.line(follow.unseen ? "chat.jump_latest_something_new" : "chat.jump_to_latest"))
                .accessibilityLabel(words.line(follow.unseen ? "chat.jump_latest_something_new" : "chat.jump_to_latest"))
                .accessibilityIdentifier("chat.jump_to_latest")
                .padding(.bottom, 10)
            }
        }
        }
        // A new version's See version: that taf's Versions, as the iPad's `VersionsScreen`.
        .sheet(item: $versionsShown) { shown in
            VersionsView(model: shown.model) { versionsShown = nil }.environment(\.words, words)
        }
        // The running list's full page: a case's row closes it and opens that case's record.
        .sheet(item: $handlingPage) { shown in
            HandlingPageView(read: { [model] cursor in try await model.handlingPage(taf: shown.taf, cursor: cursor) },
                             openCase: { openHandledCase(taf: shown.taf, id: $0) }, close: { handlingPage = nil })
                .environment(\.words, words)
        }
        // A case the running list opened: its record, read only, as Doors draws it.
        .sheet(item: $handledCase) { thread in
            VStack(alignment: .leading, spacing: 14) {
                Button(words.line("common.back")) { handledCase = nil }.buttonStyle(OutlineButtonStyle())
                    .accessibilityIdentifier("handling.back")
                ScrollView { CaseThreadView(view: thread).id(thread.id) }
            }
            .padding(20).frame(minWidth: 520, minHeight: 480).environment(\.words, words)
        }
    }

    /// A taf's chat says "Message {taf}", and "Write the next message" while the taf works;
    /// Coach's says "Ask anything", and "Write the next message" while Coach works.
    private var placeholder: String {
        guard embedded else { return words(model.working ? "chat.write_next" : "coach.ask_anything") }
        guard case .loaded(let taf, let page) = model.state else { return words("chat.write_next") }
        return page.working || model.live != nil ? words("chat.write_next") : words("chat.message_taf", ["taf": taf.name])
    }

    /// A message refused for want of a plan, as Android's `PlanPrompt` (kiff/tafs#2193, #2198): tafs cloud's words, Choose a
    /// plan (Plan & usage) and Not now, above the box where the words wait. What a plan gives is said in Plan & usage, in
    /// KIFF's own line for each plan, not here.
    private func planPrompt(_ needed: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: needed).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(words.line("usage.choose_plan")) { model.dismissPlanPrompt(); openUsage() }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("coach.plan-prompt.choose")
                Button(words.line("common.not_now")) { model.dismissPlanPrompt() }
                    .buttonStyle(OutlineButtonStyle())
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel))
        .padding(.horizontal, 20).padding(.top, 8)
        .accessibilityIdentifier("coach.plan-prompt")
    }

    /// The message box, to the iPad's: a rounded panel with the words, and the send circle at
    /// its foot. Return sends; nothing goes until the person sends it.
    @ViewBuilder private var composer: some View {
        if case .loaded = model.state {
            VStack(alignment: .leading, spacing: 0) {
            // No internet: one quiet line just above the box, never over the thread or a card; what was read stays.
            if let line = Internet.line(here: internet.here, waiting: model.waitingHere.count, words: words) {
                Text(line).font(.system(size: 13)).foregroundColor(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26).padding(.top, 8)
                    .accessibilityIdentifier("chat.offline")
            }
            if let needed = model.planNeeded { planPrompt(needed) }
            // The files for the next message, above the box, as the iPad's `FileTray`.
            FileTray(model: model)
            // While Coach improves a taf, files in the tray wait for the next message: the words go alone.
            if model.improvementHoldsFiles {
                Text(words.line("coach.improve_no_files")).font(.system(size: 13)).foregroundColor(Theme.dim)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26).padding(.top, 8)
                    .accessibilityIdentifier("coach.improve-no-files")
            }
            // A call that didn't start says why, above this taf's box only.
            if let talk, !model.isCoach { VoiceErrorLine(voice: talk.voice, cloudID: talk.cloudID) }
            VStack(alignment: .leading, spacing: 4) {
                // While Coach or the taf works, the box asks for the next message, as on the iPad.
                // It wraps and grows, as the iPad's box: Return sends, Shift-Return a new line.
                GeometryReader { box in
                    ComposerText(text: $model.draft, placeholder: placeholder, onSubmit: { send() })
                        .preference(key: ComposerWidth.self, value: box.size.width)
                }
                .frame(height: ComposerText.height(of: model.draft, width: composerWidth, fontSize: 16, maxLines: 6))
                .onPreferenceChange(ComposerWidth.self) { composerWidth = $0 }
                .padding(.horizontal, 14).padding(.vertical, 10)
                HStack {
                    // The paperclip, where files can go: not on a new conversation that improves a taf.
                    if model.filesTarget != nil { AttachButton(model: model) }
                    Spacer()
                    // Speak instead of typing, as the iPad's: the words wait in the box, unsent.
                    if let dictation {
                        let mic = MicButton(dictation: dictation, text: $model.draft, hints: hints.isEmpty ? Dictating.hints(tafs: []) : hints)
                        if let voice = talk?.voice, !model.isCoach { CallHoldsMic(voice: voice) { mic } } else { mic }
                    }
                    Button { send() } label: {
                        Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundColor(Theme.onFill)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Theme.coach.opacity(model.canSend ? 1 : 0.4)))
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.canSend)
                    .accessibilityLabel(model.improving == nil ? (model.files.failedWhy ?? words.line(model.files.sendKey(working: model.working, improving: false)))
                                        : words.line(model.files.sendKey(working: model.working, improving: true)))
                }
                .padding(.horizontal, 8).padding(.bottom, 8)
            }
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.line))
            .padding(.horizontal, 12).padding(.vertical, 10)
            }
            // The iPad's bar: the background with a faint shadow upward, apart from the wash.
            .background(Theme.background.shadow(color: Theme.ink.opacity(0.06), radius: 6, x: 0, y: -2))
            // Leaving the chat stops dictating, so its words never land in another chat's box.
            .onDisappear { leave() }
            if let dictation { DictationBar(dictation: dictation) }
        }
    }

    /// Leaving the chat stops dictating, so its words never land in another chat's box, as the
    /// iPad's `.onDisappear { model.dictation.stop() }` (SetupChatView.swift:759).
    func leave() { dictation?.stop() }

    /// Sending stops dictating, as the iPad's `send()`: what was heard goes with it, as it
    /// stands in the box.
    func send() {
        dictation?.stop()
        Task { await model.send() }
    }

    /// The answer as it is written, as on the iPad: the live line, the steps done under it,
    /// then Coach's words so far.
    private func writing(_ live: LiveAnswer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(verbatim: live.line ?? words.line("chat.thinking")).font(.system(size: 13)).foregroundColor(Theme.dim)
            }
            if !live.rows.isEmpty { steps(live.rows) }
            if !live.text.isEmpty { SteadyText(text: live.text) { rich($0, live: true) } }
        }
    }

    /// A run's steps, folded, as the iPad's `StepList`: a mark, the step's words, and "not made
    /// · read first" or "{n} tries" beside them.
    private func steps(_ rows: [WorkRows.Row]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: row.status == .error ? "exclamationmark.circle" : row.status == .notMade ? "arrow.uturn.left" : "checkmark")
                        .font(.system(size: 11)).foregroundColor(row.status == .error ? Theme.no : Theme.dim).frame(width: 14)
                    Text(verbatim: words.served(row.words.hasSuffix("…") ? String(row.words.dropLast()) : row.words))
                        .font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    if row.status == .notMade {
                        Text(words.line("chat.work.not_made_read_first")).font(.system(size: 12)).foregroundColor(Theme.dim)
                    } else if row.tries > 1 {
                        Text(words.lineCount("chat.work.tries", row.tries)).font(.system(size: 12)).foregroundColor(Theme.dim)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.leading, 6)
        .overlay(Rectangle().fill(Theme.line).frame(width: 1), alignment: .leading)
        .padding(.leading, 4)
    }

    /// Coach's or a taf's words, as the iPad's `MarkdownText` draws them: no mark shows. A clean
    /// `https` link is drawn as a link and asks before anything opens (`ChatLink`); any other link
    /// is its words only, with nothing to tap.
    private func rich(_ text: String, live: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(Rich.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let spans):
                    line(spans)
                case .heading(let spans):
                    line(spans, size: 17, weight: .semibold)
                case .bullet(let spans):
                    item("•", spans)
                case .numbered(let number, let spans):
                    item(number, spans)
                case .code(let lines):
                    // As the iPad's code block: the lines as written, in mono, on the raised ground.
                    Text(verbatim: lines).font(.system(size: 14, design: .monospaced)).foregroundColor(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.raised))
                        .textSelection(.enabled)
                }
            }
        }
        // Every tap on a link in an answer comes here: it asks, naming the host the address goes to,
        // and only Open hands that address to the system browser. Nothing is fetched before.
        .environment(\.openURL, OpenURLAction { url in
            // Only a sealed link of an answer's is unsealed here; anything else opens nothing.
            if let address = ChatLink.unsealed(url) { linkAsked = LinkAsk(ask: ChatLink.ask(address), live: live) }
            return .handled
        })
    }

    /// A link tapped in an answer, waiting for its confirm.
    struct LinkAsk: Identifiable {
        let id = UUID()
        let ask: ChatLink.Ask
        let live: Bool
    }

    private func item(_ mark: String, _ spans: [Rich.Span]) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: mark).font(.system(size: 16)).foregroundColor(Theme.ink)
            line(spans)
        }
    }

    private func line(_ spans: [Rich.Span], size: CGFloat = 16, weight: Font.Weight = .regular) -> some View {
        var all = AttributedString()
        for span in spans {
            var piece = AttributedString(span.text)
            var font: Font = span.code ? .system(size: size - 1, design: .monospaced) : .system(size: size, weight: span.bold ? .semibold : weight)
            if span.italic { font = font.italic() }
            piece.font = font
            // Only a clean https address to a host that isn't tafs or KIFF becomes a link; the address kept is the one
            // written, which is what opens.
            // The link carried is sealed: a right-click's Open or Copy Link, or a drag, carries nothing that opens.
            if let address = span.link, case .open = ChatLink.ask(address) {
                piece.link = ChatLink.sealed(address)
                piece.foregroundColor = Theme.blue
                piece.underlineStyle = .single
            }
            all += piece
        }
        let text = Text(all).foregroundColor(Theme.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        // A line with a link isn't selectable: on macOS 12 a click on a link in selectable text goes to the system, past
        // `openURL` above, so the sealed link opened nothing and its confirm never showed. Every other line stays selectable.
        return Group {
            if Rich.opensAnAddress(spans) { text } else { text.textSelection(.enabled) }
        }
    }

    /// The person's message, faded until the thread has it; with why and Retry if it didn't go.
    /// What waits for the internet in the conversation shown, in order; a view of its own, so the thread's stays checkable.
    /// What the person sent that isn't in the thread yet: the message on its way or not taken, then what waits for the internet.
    /// One view of its own, so the thread's stays checkable.
    @ViewBuilder private var outgoing: some View {
        if let pending = model.pending { unsent(pending) }
        ForEach(model.waitingHere, id: \.id) { message in waitingBubble(message) }
    }

    /// Written with no internet (design/no-internet-mockup): the person's words with a dashed edge, plainly not sent, and
    /// "Waiting to send" with Don't send under it, as Windows' `WaitingBubble`.
    private func waitingBubble(_ message: WaitingMessage) -> some View {
        // The one on its way says it's sending, with no Don't send: it can't be called back now.
        let shown = model.waitingShown(message.id)
        return VStack(alignment: .trailing, spacing: 6) {
            HStack {
                Spacer(minLength: 48)
                Text(verbatim: message.text).font(.system(size: 15)).foregroundColor(Theme.ink)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.dim, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Text(verbatim: message.text + ". " + words.line(shown.label)))
            HStack(spacing: 10) {
                Text(words.line(shown.label)).font(.system(size: 13)).foregroundColor(Theme.dim)
                if shown.dontSend {
                    Button(words.line("chat.queued.dont_send")) { model.dontSend(message.id) }
                        .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        .accessibilityIdentifier("waiting.dont-send")
                }
            }
        }
        .accessibilityIdentifier("chat.waiting")
    }

    private func unsent(_ pending: CoachModel.Pending) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Spacer(minLength: 48)
                // Still going: the whole bubble at 0.7, as on the iPad; one that didn't go, fainter.
                if !pending.text.isEmpty {
                    Text(verbatim: pending.text).font(.system(size: 15)).foregroundColor(.white)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.brand))
                        .opacity(pending.failed == nil ? 0.7 : 0.45)
                }
            }
            if !pending.files.isEmpty { MessageFiles(model: model, files: pending.files).opacity(0.7) }
            if let why = pending.failed {
                HStack(spacing: 8) {
                    Text(why.isEmpty ? words.line("chat.not_sent_short") : words.line("coach.answer.failed_why", ["value": why]))
                        .font(.system(size: 12)).foregroundColor(Theme.no)
                    Button(words.line("chat.retry")) { Task { await model.retry() } }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.coach)
                }
            } else {
                Text(words.line("common.sending")).font(.system(size: 12)).foregroundColor(Theme.dim)
            }
        }
    }

    /// The AI-data consent, in tafs cloud's words: what is sent to the AI, Allow and Not now.
    private func consentSheet(_ consent: TafsCloud.AIConsent) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: words.served(consent.words.title)).font(Theme.display(20)).foregroundColor(Theme.ink)
            ForEach(Array(consent.words.lines.enumerated()), id: \.offset) { _, line in
                Text(verbatim: line).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button(consent.words.notNow) { model.declineAI() }.key(ConsentKeys.notNow)
                Spacer()
                // No key allows: consent is a deliberate click, never the Return that sent the message.
                Button(consent.words.allow) { Task { await model.allowAI() } }.key(ConsentKeys.allow)
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(width: 460)
    }

    /// Coach mode's start, as the iPad's `introBefore`: its name in 30 rounded bold in Coach's
    /// colour, then the lead in 16 soft. The lead is the Mac's own shared line: the iPad's says
    /// the person approves with Face ID, which this Mac can't do yet.
    @ViewBuilder private var intro: some View {
        if let taf = model.improving {
            improvingStart(taf)
        } else {
            VStack(alignment: .leading, spacing: 14) {
                // Board 9 before Coach is started (the iPad's `introBefore`, at its width), board 7 in
                // an empty chat with no taf or one (its `starts`): docs/window.md › Illustrations.
                switch ArtBoard.coach(started: model.state != .notStarted, improving: false, tafs: tafCount) {
                case .coachStarting?: Illustration.coachStarting.frame(maxWidth: .infinity)
                case .coachFirst?: Illustration.coachFirst
                default: EmptyView()
                }
                Text(words.line("coach.coach_mode")).font(Theme.display(30)).foregroundColor(Theme.coach)
                    .accessibilityAddTraits(.isHeader)
                Text(words.line("coach.ask_anything_line")).font(.system(size: 16)).foregroundColor(Theme.soft)
                    .fixedSize(horizontal: false, vertical: true)
                if model.isCoach, model.state == .notStarted { startArea }
            }
        }
    }

    /// Start, for an account with no Coach yet, as the iPad's `introBefore`: Start on a Mac whose
    /// security key approves (the PIN sheet asks for its PIN); else why it can't, in the words for
    /// a device that can't approve, while Coach is started on the phone and read again here until
    /// it's there.
    @ViewBuilder private var startArea: some View {
        if let why = model.setupError {
            Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
        if let start {
            Button(words.line(model.startingSetup ? "common.starting" : "coach.start")) { Task { await start() } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(model.startingSetup)
        } else if let askPhone, model.toolsAsk != nil {
            startAskArea(askPhone).task { await model.followStart() }
        } else {
            Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .task { await model.followStart() }
        }
    }

    /// Start on a Mac that asks its phone (3.1), as a held call's Approve once asked of the phone (M1-M3): while the ask
    /// waits, the phone's name, the time left and Cancel; once it's over, its outcome in one line, and Ask again where the
    /// design offers it. The phone starts Coach; this Mac follows it.
    @ViewBuilder private func startAskArea(_ askPhone: @escaping () async -> Void) -> some View {
        PhoneAskArea(ask: model.startAsk, asking: model.askingPhone, what: words("coach.start"), first: words.line("coach.start"),
                     send: askPhone, cancel: cancelAskPhone, id: "coach.start")
    }

    /// A new conversation on a taf, as the iPad's `starts` while improving: what it's about as
    /// a choice (a new taf, or this one), "Improve {taf}", what Coach starts from, and three
    /// examples that send as they are.
    private func improvingStart(_ taf: CoachModel.Improving) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                startChoice(words("home.new_taf"), selected: false) { model.newChat() }
                startChoice(words("coach.improve_taf", ["taf": taf.name]), selected: true) {}
            }
            .padding(3)
            .background(Theme.panel)
            .overlay(Capsule().stroke(Theme.line))
            .clipShape(Capsule())
            .accessibilityElement(children: .contain)
            .accessibilityLabel(words.line("coach.what_conversation_about"))
            Text(words.line("coach.improve_taf", ["taf": taf.name])).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(words.line("coach.improve_line", ["name": taf.name])).font(.system(size: 15)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Self.improveExamples, id: \.self) { key in
                Button { Task { await model.send(example: words(key)) } } label: {
                    Text(words.line(key)).font(.system(size: 15)).foregroundColor(Theme.ink).multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 12)
                        .background(Theme.panel)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.sending)
            }
        }
        .padding(.vertical, 16)
    }

    /// The iPad's `improveExamples`, by their keys.
    static let improveExamples = ["coach.improve.how_is_it_going", "coach.improve.why_refused", "coach.improve.cant_find_work"]

    private func startChoice(_ title: String, selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button { if !selected { action() } } label: {
            Text(verbatim: words.drawn(title)).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                .foregroundColor(selected ? Theme.onFill : Theme.coach)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(selected ? Theme.coach : Color.clear)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(model.sending)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }


    /// "Worked for 32 s", which opens the steps the run took.
    private func workFold(_ work: Thread.Work, id: Int) -> some View {
        let rows = work.rows
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                if unfolded.contains(id) { unfolded.remove(id) } else { unfolded.insert(id) }
            } label: {
                HStack(spacing: 4) {
                    Text(words.line("chat.work.worked_for", ["ms": work.took(words)])).font(.system(size: 13)).foregroundColor(Theme.dim)
                    if !rows.isEmpty {
                        Image(systemName: unfolded.contains(id) ? "chevron.down" : "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundColor(Theme.dim)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(rows.isEmpty)
            if unfolded.contains(id) { steps(rows) }
        }
    }

    /// A time in the chat: the time today, else the date and the time.
    /// A message of the person's that answers a card this chat shows (`Thread.Page.answersCard`).
    static func hidden(_ item: Thread.Item, in page: Thread.Page) -> Bool {
        if case .message(let m, _) = item { return page.answersCard(m) }
        return false
    }

    @ViewBuilder private func item(_ item: Thread.Item) -> some View {
        switch item {
        case .message(let message, _):
            if message.isNote {
                Text(verbatim: message.text).font(.system(size: 12)).foregroundColor(Theme.dim)
            } else if message.isContinued {
                // Where this chat picks up a quiet one: tafs cloud's words as sent, a quiet divider, not a taf's line.
                HStack(spacing: 10) {
                    Rectangle().fill(Theme.line).frame(height: 1)
                    Text(verbatim: CallNames.visible(message.text)).font(.system(size: 12)).foregroundColor(Theme.dim)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                    Rectangle().fill(Theme.line).frame(height: 1)
                }
                .padding(.vertical, 4)
                .accessibilityElement(children: .combine)
            } else {
                // The words are a person's or the model's: plain text, never a line of the app's.
                if message.spoken {
                    // A call's turn: the person's or the voice's, marked as said in a call; the voice's never as the taf's.
                    SpokenTurn(message: message)
                } else if message.fromPerson {
                    // The person's words on the brand's gradient, then the files sent with them.
                    VStack(alignment: .trailing, spacing: 6) {
                        if !message.text.isEmpty {
                            HStack {
                                Spacer(minLength: 48)
                                Text(verbatim: message.text).font(.system(size: 15)).foregroundColor(.white)
                                    .textSelection(.enabled)
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.brand))
                            }
                        }
                        if !message.attachments.isEmpty {
                            MessageFiles(model: model, files: message.attachments, sentAt: message.at)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    // Coach's words, as text on the page, with no bubble; its work folded above them.
                    VStack(alignment: .leading, spacing: 8) {
                        if let work = message.work { workFold(work, id: item.id) }
                        // Where the run's result went: tafs cloud's line, above the taf's words (the iPad's `RunLine`).
                        if let above = message.runLines.above { runLine(above) }
                        rich(message.text)
                        // What the run did, counted from the record: tafs cloud's line, under them.
                        if let under = message.runLines.under { runLine(under) }
                        // A connection its work asked for that was refused: tafs cloud's lines, never folded.
                        if let refused = message.refusedLines { refusedLines(refused) }
                    }
                    // Report this answer, on an answer that can be reported, as the iPad's `reportable`.
                    .contextMenu {
                        if AnswerReport.can(message) {
                            Button { reporting = ReportedAnswer(message: message) } label: {
                                Label(words.line("report.menu"), systemImage: "flag")
                            }
                        }
                    }
                }
            }
        case .card(let card, _):
            self.card(card)
        case .held(let exception, _):
            // In a taf's chat, KIFF's held call where the taf made it, as the iPad's `HeldCallCard`, while Needs you
            // lists it; once answered it's gone, and its outcome is the Record's line. Elsewhere, Needs you's line.
            if let extras, let held = extras.held(exception) {
                held
            } else {
                waiting(words("coach.needs_you_approve"))
            }
        case .drive(let drive, _):
            // What Coach did while it drove the phone, where the drive ended (docs/drive.md).
            DriveRecap(drive: drive)
        case .other:
            EmptyView()
        }
    }

    /// Ask Coach for an `ask_coach` card's words; nil without it.
    private func askingCoach(_ text: String) -> (() -> Void)? {
        guard let askCoach else { return nil }
        return { askCoach(text) }
    }

    /// A card, by its kind, as the iPad draws each.
    @ViewBuilder private func card(_ card: Thread.Card) -> some View {
        if let text = card.askCoach {
            AskCoachCard(text: text, ask: askingCoach(text))
        } else if let ask = card.askTaf {
            // The taf's name from the list, never Coach's; its button only where the list has it and the person may use it;
            // gone once the list is read, or at once for a card that names none.
            let taf = ask.taf.flatMap { id in tafs.first { $0.tafID == id } }
            AskTafCard(text: ask.text, tafName: taf?.name,
                       open: taf.flatMap { $0.tafID }.flatMap { id in usesTaf(id) ? openTafChat.map { open in { open(id, ask.text, card.id) } } : nil },
                       gone: taf == nil && (tafsRead || ask.taf == nil))
        } else if let door = card.door {
            DoorDraftCard(model: model, taf: door.taf, draft: door.draft,
                          tafName: tafs.first { $0.tafID == door.taf }?.name ?? "", manages: managesTaf(door.taf))
        } else if let event = card.appEvent {
            AppEventCard(model: model, card: card, event: event, tafName: tafs.first { $0.tafID == event.taf }?.name ?? "",
                         manages: managesTaf(event.taf))
        } else if card.isPlan {
            // Beside the conversation while "Taking shape" shows, as the iPad's (SetupChatView.swift:86).
            if !shaping { plan(card) }
        } else if card.isImprovement {
            improvement(card)
        } else if card.isHandOver {
            handOver(card)
        } else if let ended = card.ended, card.type == "sign_in" || card.grants || card.type == "approval" {
            // Its request ended, though the chat goes on: tafs cloud's words, and Ask again where it can be; never a button that
            // answers what's over.
            EndedRequestCard(title: card.title, ended: ended) { ask in Task { await model.sendAgain(ask) } }
        } else if card.type == "sign_in" {
            signIn(card)
        } else if card.grants {
            approval(card)
        } else if card.type == "notice" {
            notice(card)
        } else if card.type == "questions" {
            questions(card)
        } else if let knob = card.knobDraft, let make = tafPages {
            // Coach's dial draft, as the iPad's: tafs cloud's words for it, and Make it live with this Mac's key.
            KnobDraftCard(tafName: tafs.first { $0.tafID == knob.taf }?.name ?? "", version: knob.version,
                          manages: managesTaf(knob.taf), pages: make(knob.taf))
        } else if card.type == "drive" {
            // Coach asking to drive the phone's screen: approved only there (docs/drive.md), so shown here, never answered.
            DriveAsk(card: card, state: model.drive(card))
        } else if card.drawsAsChoice {
            choice(card)
        } else if let line = card.phoneLine {
            PhoneLineCard(line: line, answered: card.answered, open: line.taf.flatMap { (taf: String) -> (() -> Void)? in
                // The route's own gate (`needs: manages`): its button only for whoever manages the taf.
                guard managesTaf(taf), let open = openTafSetup else { return nil }
                return { open(taf) }
            })
        } else if card.isOtherKind {
            // A kind a newer tafs draws: said, with nothing to answer here (the iPad's `OtherDeviceCard`).
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: words.line("coach.card_other_device")).font(.system(size: 14)).foregroundColor(Theme.ink)
                if let expires = card.expires {
                    Text(verbatim: words.line("needs_you.answer_by", ["time": ChatDay.deadline(expires, words: words, zone: AccountTime(timeZone).zone)]))
                        .font(.system(size: 12)).foregroundColor(Theme.soft)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel))
            .accessibilityElement(children: .combine)
        }
    }

    /// The plan: tafs cloud's line and the step in hand with its mark, opening to every step.
    private func plan(_ card: Thread.Card) -> some View {
        let current = card.plan.first { $0.status == "active" } ?? card.plan.first { $0.status != "done" && $0.status != "skipped" } ?? card.plan.last
        return VStack(alignment: .leading, spacing: 8) {
            Button { planOpen.toggle() } label: {
                HStack(spacing: 10) {
                    if !planOpen, let current { mark(current.status, size: 16) }
                    VStack(alignment: .leading, spacing: 2) {
                        Eyebrow(text: card.planLine ?? words("coach.plan.progress", ["done": words.number(card.planDone), "total": words.number(card.plan.count)]))
                        if !planOpen, let current {
                            Text(verbatim: current.label).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink).lineLimit(1)
                        }
                    }
                    Spacer()
                    Image(systemName: planOpen ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundColor(Theme.soft)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.line(planOpen ? "coach.plan.fold" : "coach.plan.show"))
            if planOpen {
                ForEach(Array(card.plan.enumerated()), id: \.offset) { _, step in
                    HStack(spacing: 10) {
                        mark(step.status, size: 18)
                        Text(verbatim: step.label).font(.system(size: 14, weight: step.status == "active" ? .semibold : .regular))
                            .foregroundColor(step.status == "pending" || step.status == "skipped" ? Theme.dim : Theme.ink)
                            .strikethrough(step.status == "skipped")
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel))
    }

    /// A plan step's mark: done, failed, an amber ring while active, else a faint ring.
    @ViewBuilder private func mark(_ status: String, size: CGFloat) -> some View {
        switch status {
        case "done": Image(systemName: "checkmark.circle.fill").font(.system(size: size)).foregroundColor(Theme.ok)
        case "failed": Image(systemName: "exclamationmark.circle.fill").font(.system(size: size)).foregroundColor(Theme.no)
        case "active": Circle().stroke(Theme.amber, lineWidth: 2).frame(width: size - 2, height: size - 2).frame(width: size, height: size)
        default: Circle().stroke(Theme.dim.opacity(0.5), lineWidth: 1.5).frame(width: size - 2, height: size - 2).frame(width: size, height: size)
        }
    }

    /// A note Coach leaves in the chat, as the iPad's: a panel in its tone's colour.
    private func notice(_ card: Thread.Card) -> some View {
        let tone: Color = card.tone == "error" ? Theme.no : card.tone == "warning" ? Theme.amber : card.tone == "success" ? Theme.ok : Theme.soft
        let titleColor: Color = card.tone == "error" ? Theme.no : card.tone == "warning" ? Theme.amberText : card.tone == "success" ? Theme.ok : Theme.soft
        return VStack(alignment: .leading, spacing: 4) {
            if let title = card.title { Text(verbatim: title).font(.system(size: 14, weight: .semibold)).foregroundColor(titleColor) }
            if let text = card.text { Text(verbatim: text).font(.system(size: 14)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            // A rules notice: KIFF's own rows for each Card its rules make, the rows an Agree under it stands on.
            if let groups = card.noticeRows {
                if let cardTitle = Thread.Card.served(card.cardTitle) {
                    Text(verbatim: cardTitle).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink).padding(.top, 6)
                }
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    VStack(alignment: .leading, spacing: 2) {
                        if let title = group.title {
                            Text(verbatim: title).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                        }
                        ForEach(Array(group.lines.enumerated()), id: \.offset) { _, line in
                            Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tone.opacity(0.10)))
    }

    /// One of tafs cloud's lines about a run, beside the taf's own words, as the iPad's `RunLine`: small and secondary,
    /// drawn as written. The app adds no word of its own and counts nothing.
    private func runLine(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 13)).foregroundColor(Theme.soft)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
    }

    /// A refused connection's lines, each as tafs cloud wrote it, as the iPad's `RefusedLines`: the step's in the
    /// failure colour, then why and what to do next.
    private func refusedLines(_ refused: Thread.Message.Refused) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let words = Thread.Message.line(refused.words) {
                Text(verbatim: words).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.no)
            }
            if let why = refused.why { Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.soft) }
            if let next = Thread.Message.line(refused.next) { Text(verbatim: next).font(.system(size: 13)).foregroundColor(Theme.soft) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .accessibilityElement(children: .combine)
    }

    /// An answered card, folded into one line, as the iPad's `OutcomeLine`.
    /// `more`: a click opens the card again, which the iPad marks with a ⌄ at the line's end.
    private func outcomeLine(_ symbol: String, _ color: Color, _ text: String, detail: String? = nil, more: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14)).foregroundColor(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: text).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                if let detail { Text(verbatim: detail).font(.system(size: 12)).foregroundColor(Theme.soft) }
            }
            Spacer(minLength: 0)
            if more { Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundColor(Theme.dim).accessibilityHidden(true) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.raised.opacity(0.6)))
    }

    /// The hand-over: the taf Coach made, what it does, its tools, and the way to it. When it
    /// failed, why, and no button; when it needs a plan, the way to choose one.
    private func handOver(_ card: Thread.Card) -> some View {
        let name = card.tafName ?? ""
        return VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: words.line("coach.result.set_up", ["taf": name]), color: Theme.ok)
            if let text = card.text { Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink).fixedSize(horizontal: false, vertical: true) }
            if !card.tools.isEmpty {
                // In words, as the iPad's (`KIFFMapping.toolWords`), never a tool's own name.
                // Each by its approval's title, else in words, as the iPad's `toolTitle` (SetupChatView.swift:1446).
                Text(verbatim: model.toolWords(card).joined(separator: " · ")).font(.system(size: 13)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
            }
            if let failed = card.outcome?.failed {
                Text(words.line("coach.not_set_up", ["name": name, "why": failed])).font(.system(size: 14)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                Text(words.line("coach.coach_knows")).font(.system(size: 13)).foregroundColor(Theme.dim)
            } else {
                if let needed = card.outcome?.planNeeded {
                    Text(verbatim: needed).font(.system(size: 13)).foregroundColor(Theme.amberText).fixedSize(horizontal: false, vertical: true)
                    outline(words("usage.choose_plan"), color: Theme.ink, openUsage)
                }
                if card.tafAgent.map(listed.contains) == true {
                    Button { openTaf(card.tafAgent) } label: {
                        Text(verbatim: card.yes ?? words.line("coach.result.see_it", ["taf": name])).font(.system(size: 16, weight: .semibold)).foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.brand)).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(words.line("coach.setting_up", ["name": name])).font(.system(size: 13)).foregroundColor(Theme.dim)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.ok))
    }

    /// The iPad's outlined button: 15 medium, at least 48 high, corner 14, its colour at 0.4.
    private func outline(_ title: String, color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title).font(.system(size: 15, weight: .medium)).foregroundColor(color)
                .frame(maxWidth: .infinity, minHeight: 48)
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(color.opacity(0.4)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// A sign-in, as the iPad's: "Needs you · sign in", "Sign in at {app}", its note, and Not
    /// now. Signing in is on the phone for now; Not now grants nothing.
    @ViewBuilder private func signIn(_ card: Thread.Card) -> some View {
        if card.answered != nil || !card.waitsForPerson {
            if let answered = card.answered { outcomeLine("checkmark.circle.fill", Theme.ok, [answered, card.service].compactMap { $0 }.joined(separator: " · ")) }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                Eyebrow(text: words.line("coach.sign_in.eyebrow"), color: Theme.amberText)
                Text(card.service.map { words.line("coach.sign_in.at", ["vendor": $0]) } ?? words.line("coach.sign_in.at_vendor"))
                    .font(.system(size: 20, weight: .bold, design: .rounded)).foregroundColor(Theme.ink)
                if let note = card.note ?? card.text { Text(verbatim: note).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true) }
                // A sign-in that asks for more than the job, said above the button, in tafs cloud's words.
                if let wider = card.widerWords { WiderLine(words: wider) }
                if let send = grantAsk(card) {
                    // A Mac that can't sign: the phone approves the request, and finishes the sign-in on the app's own page.
                    PhoneAskArea(ask: model.grantPhoneAsks[card.key], asking: model.askingPhoneGrant == card.key,
                                 what: words("approval.approve"), first: words.line("approval.approve"), send: send,
                                 cancel: grantCancel(card), id: "approval.sign-in", addPhone: addPhone)
                } else if !canApprove, model.cardRead(card) != .read {
                    CardReadingLine(model: model, card: card)
                } else {
                    Text(words.line("approval.device_can_not_approve_approve")).font(.system(size: 12)).foregroundColor(Theme.soft)
                }
                if model.answering == card.key {
                    Text(words.line("coach.answering")).font(.system(size: 13)).foregroundColor(Theme.soft)
                } else {
                    Button { Task { await model.decline(card) } } label: {
                        Text(verbatim: card.no ?? words.line("common.not_now")).font(.system(size: 14)).foregroundColor(Theme.dim)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.answering != nil)
                }
                if let why = model.notAnswered[card.key] {
                    Text(words.line("coach.answer.failed_why", ["value": why])).font(.system(size: 12)).foregroundColor(Theme.no)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
            .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.amber))
        }
    }

    /// The phone's ask for a connection card (3.1): offered while this Mac can't sign and the card is one KIFF takes, and
    /// kept once asked, so its wait and outcome stay drawn.
    private func grantAsk(_ card: Thread.Card) -> (() async -> Void)? {
        guard !canApprove else { return nil }
        if SetupApproval.connectionAlone(card), let ask = askPhoneGrant, let tenant = askTenant,
           model.grantPhoneAsk(card, tenant: tenant) != nil || model.grantPhoneAsks[card.key] != nil {
            return { await ask(card) }
        }
        // The taf's own Card, where this Mac can't sign it: the phone confirms KIFF's draft at the version drawn here.
        if card.draft != nil, let ask = askPhoneCard, model.cardPhoneAskable(card) || model.grantPhoneAsks[card.key] != nil {
            return { await ask(card) }
        }
        return nil
    }

    private func grantCancel(_ card: Thread.Card) -> (() async -> Void)? {
        guard let cancel = cancelAskPhoneGrant else { return nil }
        return { await cancel(card) }
    }

    /// An approval, as the iPad's `SetupApproval` (SetupChatView.swift:1523-1546): one a newer request
    /// for the same connection replaced folds to a line of history; an answered one to a line of what
    /// was approved or declined; each opens again with a click, as `SetupApprovalCard`. Waiting or
    /// failed, the card. One Coach took back, or the person wrote past, folds to that line, as a question card does.
    private func approval(_ card: Thread.Card) -> some View {
        let replaced = model.replaced(card)
        let grant = model.grant(for: card)
        let draft = card.draft.flatMap { model.drafts[$0]?.draft }
        let state = ApprovalLines.state(card, grant: grant)
        let open = opened.contains(card.key)
        let done = state == .done
        let lines = ApprovalLines.signedLines(state, draft: draft)
        return Group {
            if case .noted(let note) = state {
                // tafs cloud answered it (a connection from an earlier chat or another taf, or the rules first): its note
                // alone, never Approve, the grant's text, or a failure. Without a note, nothing.
                if let note { outcomeLine("info.circle.fill", Theme.dim, note) }
            } else if replaced && !open {
                // A newer request for this connection is below: this one is history, and never shows
                // that connection's live state or its error.
                Button { opened.insert(card.key) } label: {
                    outcomeLine("arrow.down.circle.fill", Theme.dim, ApprovalLines.replacedLine(card, words), more: true).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(words("coach.shows_earlier_request"))
            } else if (done || state == .declined) && !open {
                Button { opened.insert(card.key) } label: {
                    outcomeLine(done ? "checkmark.circle.fill" : "minus.circle.fill", done ? Theme.ok : Theme.dim,
                                ApprovalLines.outcome(card, state, grant: grant, draft: draft, words),
                                detail: lines.isEmpty ? nil : lines.joined(separator: "\n"), more: true)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(words("coach.shows_approval"))
            } else if card.takenBack && !open {
                // Coach took it back, as the question card is: tafs cloud's words for it, or that Coach changed the request
                // where none come, never as approved or declined, and nothing left to tap. It was drawn as nothing before.
                outcomeLine("arrow.uturn.backward.circle", Theme.dim, card.takenBackWords ?? words("coach.setup_changed_request_see_below"))
            } else if card.answerState == "wrote" && !open {
                // Answered by a message the person typed while it waited: folded, never as approved, nothing to tap.
                outcomeLine("checkmark.circle.fill", Theme.ok, words("coach.answer.wrote"))
            } else if replaced || open || card.waitsForPerson || state.isFailure {
                SetupApprovalCard(model: model, card: card, replaced: replaced, state: state, grant: grant, canApprove: canApprove,
                                  open: open, fold: { opened.remove(card.key) }, askPhone: grantAsk(card), cancelAsk: grantCancel(card),
                                  addPhone: addPhone)
            }
        }
    }

    /// Several questions at once, as the iPad's `QuestionsCard` (QuestionsCard.swift:17-24):
    /// answered, one folded line, "Your answers · {tafs cloud's words}"; with no answer, whatever
    /// `waits` says, the card, in Coach's own chat for someone who may use Coach; else what it asks.
    @ViewBuilder private func questions(_ card: Thread.Card) -> some View {
        if card.answerState == "answered" {
            outcomeLine("checkmark.circle.fill", Theme.ok, words("coach.questions.your_answers") + (card.answered ?? ""))
        } else if card.takenBack {
            // Coach took it back: tafs cloud's own words for that, or that Coach changed the request where it sends none (as
            // Windows says it), and never
            // that the person answered it, since Coach takes a card back for other reasons too. Nothing left to tap.
            outcomeLine("arrow.uturn.backward.circle", Theme.dim, card.takenBackWords ?? words("coach.setup_changed_request_see_below"))
        } else if card.answerState == "wrote" {
            // Answered by a message the person typed while it waited (tafs cloud's `wrote`): folded, and no choice left to
            // give a second, different answer.
            outcomeLine("checkmark.circle.fill", Theme.ok, words("coach.answer.wrote"))
        } else if card.answerState == "no_answer" {
            // It stopped waiting with no answer, and Coach didn't take it back: tafs cloud's own word for that, as the other apps
            // draw it, and nothing left to tap on a card that no longer waits.
            outcomeLine("clock", Theme.dim, words("coach.answer.no_answer"))
        } else if let old = model.oldAnswer(card) {
            // Sent the old way, as a message: read back in Coach's labels and the person's words.
            outcomeLine("checkmark.circle.fill", Theme.ok, words("coach.questions.your_answers") + (QuestionAnswers.words(old, questions: card.questions, words) ?? old))
        } else if model.isCoach, mayUseCoach, card.isQuestions {
            QuestionsCard(model: model, card: card, mayUseCoach: mayUseCoach)
        } else {
            asking(card)
        }
    }

    /// A choice or a question: what it asks, as Coach wrote it, then its pills. Answered: one
    /// folded line, "{question} · {chosen}".
    @ViewBuilder private func choice(_ card: Thread.Card) -> some View {
        if let answered = card.answered {
            outcomeLine("checkmark.circle.fill", Theme.ok, [card.title ?? card.text, answered].compactMap { $0 }.joined(separator: " · "))
        } else {
            asking(card)
        }
    }

    /// The card's options as drawn: without the chat's page, never an Agree (fails closed).
    private func drawnOptions(_ card: Thread.Card) -> [Thread.Card.Option] {
        if case .loaded(_, let page) = model.state { return page.drawnOptions(card) }
        return card.options.filter { $0.value != "agree" }
    }

    /// As `drawnOptions`: with no page read, an offered Agree is held back.
    private func holdsBackAgree(_ card: Thread.Card) -> Bool {
        if case .loaded(_, let page) = model.state { return page.holdsBackAgree(card) }
        return card.options.contains { $0.value == "agree" }
    }

    private func asking(_ card: Thread.Card) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title = card.title { Text(verbatim: title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink) }
            if let text = card.text { rich(text) }
            if card.waitsForPerson, card.isChoice {
                if model.answering == card.key {
                    Text(words.line("coach.answering")).font(.system(size: 13)).foregroundColor(Theme.soft)
                } else {
                    // The choices wrap onto more rows, as the iPad's WrapRow, never squeezed.
                    // An Agree only under rules the person read above it (`Page.drawnOptions`): never agreed blind.
                    let options = drawnOptions(card)
                    // When the Agree is held back, say why, above what stays, with a fresh read of the chat (the notice
                    // may still arrive, and Agree then shows under it). The same rule on the iPhone and Android.
                    if holdsBackAgree(card) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(words.line("coach.rules_not_shown")).font(.system(size: 13)).foregroundColor(Theme.amberText)
                                .fixedSize(horizontal: false, vertical: true)
                            Button(words.line("common.try_again")) { Task { await model.load() } }.buttonStyle(.link).font(.system(size: 13))
                        }
                    }
                    WrapRow(count: options.count) { index in
                        let option = options[index]
                        Button { Task { await model.answer(card, with: option) } } label: {
                            Text(verbatim: option.label).font(.system(size: 14)).foregroundColor(Theme.ink)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(Capsule().fill(Theme.panel)).overlay(Capsule().stroke(Theme.ink.opacity(0.18)))
                                // Clipped to the pill, as the iPad: no sliver past its ends.
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(model.answering != nil)
                    }
                }
                if let why = model.notAnswered[card.key] {
                    Text(words.line("coach.answer.failed_why", ["value": why])).font(.system(size: 12)).foregroundColor(Theme.no)
                }
            } else if card.waitsForPerson {
                waiting(words("coach.needs_you_question"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func waiting(_ line: String) -> some View {
        HStack(spacing: 8) {
            Circle().fill(Theme.amber).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(line).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.panel))
    }
}

/// The keys of the AI-data consent's two answers. Return and Space answer nothing: the
/// person has just pressed Return to send, and one more must not say yes to sending their
/// words to the AI. Esc says Not now.
enum ConsentKeys {
    static let allow: KeyboardShortcut? = nil
    static let notNow: KeyboardShortcut? = .cancelAction
}

private extension View {
    /// A key for a button, or none. (The system's own optional form needs macOS 12.3.)
    @ViewBuilder func key(_ shortcut: KeyboardShortcut?) -> some View {
        if let shortcut { keyboardShortcut(shortcut) } else { self }
    }
}

/// Cells in rows that wrap at the width they are given, as the iPad's `WrapRow`. A Mac on
/// macOS 12 has no `Layout`, so each cell is placed by alignment guides.
struct WrapRow<Cell: View>: View {
    let count: Int
    let spacing: CGFloat
    let cell: (Int) -> Cell
    @State private var height: CGFloat = 0

    init(count: Int, spacing: CGFloat = 8, @ViewBuilder cell: @escaping (Int) -> Cell) {
        self.count = count
        self.spacing = spacing
        self.cell = cell
    }

    var body: some View {
        GeometryReader { space in placed(in: space.size.width) }
            .frame(height: height)
    }

    private func placed(in width: CGFloat) -> some View {
        var x: CGFloat = 0
        var y: CGFloat = 0
        return ZStack(alignment: .topLeading) {
            ForEach(0..<count, id: \.self) { index in
                cell(index)
                    .padding(.trailing, spacing).padding(.bottom, spacing)
                    .alignmentGuide(.leading) { d in
                        // A cell that doesn't fit what is left of the row starts the next one.
                        if x != 0, abs(x - d.width) > width {
                            x = 0
                            y -= d.height
                        }
                        let placedAt = x
                        x = index == count - 1 ? 0 : x - d.width
                        return placedAt
                    }
                    .alignmentGuide(.top) { _ in
                        let placedAt = y
                        if index == count - 1 { y = 0 }
                        return placedAt
                    }
            }
        }
        .background(GeometryReader { drawn in Color.clear.preference(key: WrapHeight.self, value: drawn.size.height) })
        .onPreferenceChange(WrapHeight.self) { height = $0 }
    }
}

/// Coach's width, as drawn.
private struct CoachWidth: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Where the chat's thread ends, from the top of its scroll view.
private struct ThreadFoot: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The chat's scroll view's height.
private struct ThreadHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// Where the chat's thread starts in its scroll view: lower as it scrolls down.
private struct ThreadTop: PreferenceKey {
    static let space = "coach-thread"
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

private struct WrapHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A taf's card handing a setting to Coach, as the iPad's `AskCoachCardView` (TafChatView.swift:812-826):
/// the person's request in the taf's words, and Ask Coach, which opens Coach on this taf with them
/// in the box to send, as written or changed. Nothing is sent. Someone who can't change the taf
/// reads it alone.
struct AskCoachCard: View {
    @Environment(\.words) private var words
    let text: String
    let ask: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let ask {
                Button(words.line("coach.ask"), action: ask).buttonStyle(OutlineButtonStyle())
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
    }
}

/// Coach's `ask_taf`, as the iPad's `AskTafCard`: the taf's name, the person's words, and "Open in the taf's chat", which
/// opens its own chat with them in the box and sends nothing; no button for a taf the list doesn't hold, which, once read,
/// says it's gone.
struct AskTafCard: View {
    @Environment(\.words) private var words
    let text: String
    let tafName: String?
    let open: (() -> Void)?
    let gone: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let tafName {
                Text(verbatim: tafName).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.dim)
            }
            Text(verbatim: text).font(.system(size: 15)).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            if let open {
                Button(words.line("record.open_taf_chat"), action: open).buttonStyle(OutlineButtonStyle())
                    .accessibilityIdentifier("ask-taf.open")
            } else if gone {
                Text(words.line("taf.gone")).font(.system(size: 13)).foregroundColor(Theme.dim)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
    }
}

/// A door Coach drafted, as the iPad's `DoorDraftCard` (APIDoorViews.swift:324-418): the draft read from tafs cloud
/// (the card carries no words of Coach's), its app's name, what it can hand the taf, what the taf does, the fields it
/// sends, what it gets back, the own-words line and its risk in amber, and the door's boundary. Approving opens the
/// door and shows its first key once, which this Mac doesn't show (as a door's New key): for whoever manages the taf,
/// Approve says to approve on another device and sends nothing. A draft already made into a door says so in tafs
/// cloud's words in the ok colour; a read that fails says why.
/// A drafted door's first key, as a sheet's item.
private struct KeyShown: Identifiable {
    let added: CloudClient.AddedAPIDoor
    var id: String { added.key.id }
}

struct DoorDraftCard: View {
    @Environment(\.words) private var words
    @ObservedObject var model: CoachModel
    let taf: String
    let draft: String
    let tafName: String
    let manages: Bool
    @State private var read: DoorDraft?
    @State private var failed: String?
    @State private var used = false
    @State private var gated: String?
    @State private var approving = false
    @State private var approved = false
    @State private var added: CloudClient.AddedAPIDoor?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow(text: words.line("door.api.draft_kind"))
            if let d = read { drawn(d) }
            if let failed {
                Text(verbatim: failed).font(.system(size: 13)).foregroundColor(used ? Theme.ok : Theme.no)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(used ? "door.draft.used" : "door.draft.failed")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .task(id: draft) { await load() }
        // The first key, this once, in its own sheet kept out of capture: closing it forgets the key.
        .sheet(item: Binding(get: { added.map { KeyShown(added: $0) } }, set: { if $0 == nil { added = nil } })) { shown in
            IssuedKeySheet(key: shown.added.key, door: shown.added.door) { added = nil }.environment(\.words, words)
        }
    }

    @ViewBuilder private func drawn(_ d: DoorDraft) -> some View {
        Text(verbatim: d.name).font(.system(size: 17, weight: .semibold)).foregroundColor(Theme.ink)
        Text(words.line("door.api.draft_scope", ["app": d.name, "taf": tafName])).font(.system(size: 14)).foregroundColor(Theme.soft)
            .fixedSize(horizontal: false, vertical: true)
        Text(words.line("door.api.draft_will", ["taf": tafName, "job": d.job])).font(.system(size: 15)).foregroundColor(Theme.ink)
            .fixedSize(horizontal: false, vertical: true)
        if !d.fields.isEmpty {
            Eyebrow(text: words.line("door.api.draft_sends"))
            ForEach(Array(d.fields.enumerated()), id: \.offset) { _, field in
                Text(verbatim: DoorDraft.line(field)).font(.system(size: 13, design: .monospaced)).foregroundColor(Theme.ink)
            }
        }
        if !d.outcomes.isEmpty {
            Text(words.line("door.api.draft_back", ["outcomes": words.list(d.outcomes)])).font(.system(size: 14)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        if d.text { ownWords(d) }
        Text(words.line("door.api.boundary", ["taf": tafName])).font(.system(size: 13)).foregroundColor(Theme.soft)
            .fixedSize(horizontal: false, vertical: true)
        if approved {
            Text(words.line("door.status.open")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
        } else if manages, model.signWithKey != nil {
            // On this Mac's security key, as the iPad's Approve: the door opens, and its first key is shown once.
            Button(words.line(approving ? "common.confirming" : "approval.approve")) { approve(d) }
                .buttonStyle(PrimaryButtonStyle()).disabled(approving)
                .accessibilityIdentifier("door.draft.approve")
        } else if manages {
            GatedAction(title: words.line("approval.approve"), id: "door-draft|" + d.id, color: Theme.amberText, gated: $gated)
                .accessibilityIdentifier("door.draft.approve")
        }
    }

    private func approve(_ d: DoorDraft) {
        approving = true
        Task {
            let result = await model.approveDoorDraft(taf: taf, draft: d, tafName: tafName)
            approving = false
            switch result {
            case .added(let door):
                added = door
                approved = true
                failed = nil
            case .said(let line, let ok):
                used = ok
                failed = line
            case .closed:
                break
            }
        }
    }

    @ViewBuilder private func ownWords(_ d: DoorDraft) -> some View {
        Text(words.line("door.api.draft_words", ["taf": tafName])).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ink)
        Text(words.line("door.api.draft_words_risk", ["taf": tafName, "app": d.name])).font(.system(size: 13)).foregroundColor(Theme.amberText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func load() async {
        do {
            read = try await model.doorDraft(taf: taf, draft: draft)
            failed = nil
            used = false
        } catch {
            used = DoorDraft.isUsed(error)
            failed = (error as? CloudRefusal)?.words ?? NeedsYouModel.why(error)
        }
    }
}

/// Coach's dial draft for a taf, as the iPad's `KnobDraftCard` (K4): tafs cloud's words for the version waiting, and Make it
/// live, the usual version switch with this Mac's key (`KnobPendingPanel`, as on the taf's dial). Once that version is live it
/// says so; a draft replaced since says that. Read when the card shows.
struct KnobDraftCard: View {
    @Environment(\.words) private var words
    let tafName: String
    let version: Int
    let manages: Bool
    @StateObject private var pages: TafPagesModel

    init(tafName: String, version: Int, manages: Bool, pages: @autoclosure @escaping () -> TafPagesModel) {
        self.tafName = tafName; self.version = version; self.manages = manages
        _pages = StateObject(wrappedValue: pages())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !tafName.isEmpty { Eyebrow(text: tafName + words.line("coach.will_work_like")) }
            // Its person said no to it (Decline here, on another app or to Coach): tafs cloud's word, and no yes, read from its versions.
            if let said = TafVersions.declined(pages.versionList, version, words) {
                Text(verbatim: said).font(.system(size: 14)).foregroundColor(Theme.dim).accessibilityIdentifier("coach.knob.declined")
            } else {
                KnobDraftState(dial: pages.knob, pages: pages, version: version, manages: manages)
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.raised))
        .task(id: version) { await pages.knob.load(words: words); await pages.loadVersions() }
        // A taf this Mac's list doesn't hold yet (made a moment ago, elsewhere): the list read once, so its name and who may
        // approve it come, never a card drawn empty (Android and the Mac alike, on 29 December).
        .task(id: tafName.isEmpty) { if tafName.isEmpty { await pages.refreshTafs?() } }
        .accessibilityIdentifier("coach.knob")
    }
}

/// The draft's state, read from the dial: live, waiting (with Make it live), replaced, or still being read.
private struct KnobDraftState: View {
    @Environment(\.words) private var words
    @ObservedObject var dial: TafKnobModel
    let pages: TafPagesModel
    let version: Int
    let manages: Bool

    var body: some View {
        switch Knob.draftState(dial.knob, version: version) {
        case .live:
            Text(words.line("knob.live")).font(.system(size: 14)).foregroundColor(Theme.ok)
        case .waiting(let knob):
            KnobPendingPanel(knob: knob, manages: manages, dial: dial, pages: pages)
        case .replaced:
            Text(words.line("knob.replaced")).font(.system(size: 14)).foregroundColor(Theme.dim)
        case .reading:
            if let why = dial.lastError {
                // A dial that couldn't be read says so, with a way to read it again: never a spinner with no end.
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
                    Button(words.line("common.try_again")) { Task { await dial.load(words: words) } }
                        .buttonStyle(OutlineButtonStyle()).fixedSize()
                        .accessibilityIdentifier("coach.knob.try_again")
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
    }
}

/// The chat box's measured width, read once laid out.
private struct ComposerWidth: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A card whose request tafs cloud ended (`ended`): what it asked, its words that it's over, and Ask again where it can be asked
/// anew, which sends its message to Coach. Nothing on it answers what's over.
struct EndedRequestCard: View {
    @Environment(\.words) private var words
    let title: String?
    let ended: Thread.Card.Ended
    let askAgain: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title, !title.isEmpty {
                Text(verbatim: title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            Text(verbatim: ended.words).font(.system(size: 14)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coach.card_ended")
            if let again = ended.again {
                Button(again.button) { askAgain(again.ask) }
                    .buttonStyle(OutlineButtonStyle())
                    .accessibilityIdentifier("coach.card_ended.again")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: Look.panelRadius, style: .continuous).stroke(Theme.line, lineWidth: 1))
    }
}
