import SwiftUI

@MainActor
final class ConnectAppsModel: ObservableObject {
    enum State: Equatable {
        case loading
        case loaded
        case unread(why: String)
    }

    /// The page's two tabs, as every app draws them: the apps a taf can use, and where a taf browses.
    enum Tab: CaseIterable { case apps, browsers }

    @Published private(set) var state: State = .loading
    @Published var tab: Tab = .apps
    @Published private(set) var apps: [Apps.App] = []
    @Published private(set) var canContinue = false
    /// tafs cloud's read stopped early: an app that isn't listed isn't absent.
    @Published private(set) var partial = false
    /// Coach can connect an app that isn't listed: the screen ends with "Not listed? Ask Coach".
    @Published private(set) var byKey = false
    @Published var search = ""
    /// The account's connections at planque, as this Mac last read them (`AppConnections`).
    @Published private(set) var grants: [AppConnections.Grant] = []
    /// Whether this Mac read them: without, a connected app's page says so, never an empty list.
    @Published private(set) var readsConnections = false
    /// The tafs removed since, as tafs cloud names them (`removed_tafs`).
    @Published private(set) var removedTafs: [Apps.RemovedTaf] = []
    /// tafs cloud's line when the removed tafs couldn't be read (`removed_tafs_note`).
    @Published private(set) var removedTafsNote: String?
    /// The two ways a taf uses websites, for this account, in tafs cloud's words (browser batch 2).
    @Published private(set) var ways: [BrowserWays.Way] = []
    /// The account's saved sign-ins, every one in Browsers, under the cloud browser, as the iPad's.
    @Published private(set) var savedSignIns: [BrowserWays.SavedSignIn] = []

    /// Asks planque for a cloud connection's live sign-in view, signed by this Mac's device key (Sign in again); nil
    /// where this Mac can't sign, and the button isn't offered.
    var siteSignIn: ((String) async throws -> SiteSignInView)?
    /// The sign-in view open now, and the words when it couldn't be opened.
    @Published var signInView: OpenSignIn?
    /// Watch the run (Coach step 4b), as the iPhone's: a link to watch a hosted browser connection's runs, signed by this
    /// Mac's device key, and one poll of it. Nil sends nothing and offers no Watch the run.
    var startWatch: ((String) async throws -> URL)?
    var watchFrame: ((URL) async throws -> RunWatchFrame)?
    /// The connection whose run is being watched, by its grant.
    @Published var watching: WatchedGrant?
    @Published private(set) var signInProblem: [String: String] = [:]

    /// A sign-in view to show, by the grant it's for.
    struct OpenSignIn: Identifiable, Equatable {
        let grant: String
        let view: SiteSignInView
        var id: String { grant }
    }

    /// Sign in again: a fresh one-time view from planque, opened only on planque's own origin. It grants nothing; the owner
    /// signs in to the site themselves.
    func signIn(_ item: BrowserWays.SavedSignIn) async {
        guard let siteSignIn else { return }
        signInProblem[item.id] = nil
        do {
            let view = try await siteSignIn(item.grant)
            guard view.opens else {
                signInProblem[item.id] = Words.app("error.changed")
                return
            }
            signInView = OpenSignIn(grant: item.grant, view: view)
        } catch let refusal as PlanqueClient.PlanqueError {
            if case .server(_, _, let words?) = refusal { signInProblem[item.id] = words } else { signInProblem[item.id] = NeedsYouModel.why(refusal) }
        } catch {
            signInProblem[item.id] = NeedsYouModel.why(error)
        }
    }

    /// The sign-in view closed: the list is read again, so each site's health follows.
    func signInClosed() async {
        signInView = nil
        await load()
    }

    /// A connection's saved sign-ins, as Connect apps lists them by `grant`.
    func savedSignIns(of app: Apps.App) -> [BrowserWays.SavedSignIn] {
        guard let grant = app.grant else { return [] }
        return savedSignIns.filter { $0.grant == grant }
    }
    /// The Record's newest calls, for each connection's last failed call (`AppConnections.lastFailure`), as the iPad
    /// reads its `record`, read when an app's connections open. One that can't be read is none: the line isn't drawn,
    /// nothing else changes.
    @Published private(set) var calls: [Record.Entry] = []
    /// The app whose connections are open ("Your {app} connections"), from its row's chevron.
    @Published var opened: Apps.App?
    /// How they open, for a connection's Sign in again asked for elsewhere (`signInAgain`): its action as after a click on
    /// it, on its row (`gate`) or on its page (`page`, `pageGate`). Empty from the chevron.
    @Published private(set) var openedAt = OpenedAt()
    struct OpenedAt: Hashable {
        var gate: String?
        var page: String?
        var pageGate: String?
    }
    /// A Sign in again asked for from Your brief or Needs you, until the lists it's found in are read.
    private var signingInAgain: (connection: SignInAgain, tafs: [Home.Taf])?

    /// Sign in again on Your brief's or Needs you's card: the Apps tab, never the one last open, with that connection's own
    /// Sign in again, found once the account's connections and apps are read (`SignInAgain.opens`); else that app's
    /// connections, else the Apps tab. Nothing is sent but those reads: its Sign in again says to approve on another device.
    func signInAgain(_ connection: SignInAgain, tafs: [Home.Taf]) async {
        tab = .apps
        search = ""
        closeApp()
        signingInAgain = (connection, tafs)
        await load()
    }

    /// The grant read alone, for its new sign-in: what it brings back, or that it couldn't be read. With SHA-256 for this read
    /// alone, so the list's digest is checked here and nowhere else changes.
    private func readFreshGrant(_ id: String) async -> FreshSignIn.Ready? {
        guard var source = connections, let sha256 else { return nil }
        source.sha256 = sha256
        let grant = try? await source.grantAlone(id)
        return FreshSignIn.ready(grant, tenant: source.tenant, sha256: sha256)
    }

    /// Sign in again on a connection planque marks fresh: the grant is read alone, and the person reads what the new sign-in
    /// brings back before anything is asked.
    func readFresh(_ id: String) async {
        guard asksFresh, freshReads[id] != .reading else { return }
        freshReads[id] = .reading
        freshReads[id] = await readFreshGrant(id).map { .ready($0) } ?? .unread
    }

    /// Not now: the list closes, and nothing is asked.
    func closeFresh(_ id: String) {
        guard freshAskers[id]?.waits != true else { return }
        freshReads[id] = nil
        freshAsks[id] = nil
    }

    /// Asks the phone for the new sign-in: the grant is read again first, and asked only while it brings back the list the
    /// person read. A list that changed is shown again, and nothing is asked. Signed on the phone: the connections are read again.
    func askPhoneFresh(_ id: String) async {
        guard let account, case .ready(let shown)? = freshReads[id], freshAskers[id]?.waits != true,
              freshAsks[id].map({ HeldAsk.asksAgain($0.shown) }) ?? true else { return }
        guard let calls = PhoneAsk.Calls.session(account, ask: { [weak self] in
            guard let self, let now = await self.readFreshGrant(id) else {
                self?.freshReads[id] = .unread
                return nil
            }
            guard now == shown else {
                self.freshReads[id] = .ready(now)
                return nil
            }
            return now.ask
        }) else { return }
        weak var made: PhoneAsk?
        let asker = PhoneAsk(calls: calls, still: { [weak self] in made != nil && self?.freshAskers[id] === made && self?.sessionEnded == false },
                             changed: { [weak self] in
                                 guard let self, let made, self.freshAskers[id] === made else { return }
                                 self.freshAsks[id] = made.state
                                 if made.sending { self.freshSending.insert(id) } else { self.freshSending.remove(id) }
                             }, state: freshAsks[id])
        made = asker
        freshAskers[id] = asker
        if await asker.ask() == .approved {
            freshReads[id] = nil
            await load()
        }
    }

    /// Withdraws the open ask for a new sign-in (Cancel): only KIFF's word ends it, and Sign in again asks again.
    func cancelFresh(_ id: String) async {
        await freshAskers[id]?.cancel()
    }

    /// Back to the list: the app's connections close.
    func closeApp() {
        opened = nil
        openedAt = OpenedAt()
    }

    /// Opens what a Sign in again asked for, from the lists just read.
    private func openSigningInAgain() {
        guard let pending = signingInAgain else { return }
        signingInAgain = nil
        switch SignInAgain.opens(pending.connection, apps: apps, grants: grants, tafs: pending.tafs) {
        case .connection(let app, let grant, let gate, let page):
            openedAt = page ? OpenedAt(page: grant, pageGate: gate) : OpenedAt(gate: gate)
            opened = app
        case .app(let app):
            openedAt = OpenedAt()
            opened = app
        case .apps:
            break
        }
    }

    /// Where ending a connection is done, as last worked out (`refreshRoute`): the rows draw
    /// this, so a redraw reads no Keychain and loads no Secure Enclave key. A click works it out
    /// again before anything is asked or sent.
    @Published private(set) var endRoute: ConnectionEnding.Route = .phone

    /// The connections being ended now, by the action's id (a grant's `|end`, or `clear`): its
    /// button waits until planque answered and the list was read again.
    @Published private(set) var ending: Set<String> = []
    /// What an ending said afterwards, by the action's id: planque's refusal, Clear's count, or
    /// that it wasn't done.
    @Published private(set) var notes: [String: String] = [:]

    private let cloud: CloudClient
    /// Where this Mac reads its connections; nil reads none.
    private let connections: ConnectionsSource?
    /// Touch ID, biometrics only, before this Mac ends a connection (`TouchIDOnly`).
    private let touchID: TouchIDOnly
    /// The session that asks the phone for a new sign-in (`askPhoneFresh`); nil asks none.
    private let account: AccountClient?
    /// SHA-256, for a new sign-in's read alone: its digest checked, and its list's hash (`FreshSignIn`). Nil asks none.
    private let sha256: ((Data) -> Data)?

    /// Sign in again as a new sign-in, for a connection planque marks `reconnect: "fresh"`, by the grant's id: what was read
    /// for it, the ask's state, and whether it's being sent. Read when it's clicked, never per row.
    enum FreshRead: Equatable { case reading, ready(FreshSignIn.Ready), unread }
    @Published private(set) var freshReads: [String: FreshRead] = [:]
    @Published private(set) var freshAsks: [String: PhoneAsk.State] = [:]
    @Published private(set) var freshSending: Set<String> = []
    private var freshAskers: [String: PhoneAsk] = [:]
    /// Whether this Mac can hand a new sign-in to the phone: a session, its signed reads and SHA-256.
    nonisolated var asksFresh: Bool { account != nil && connections != nil && sha256 != nil }
    private var cursor: String?
    private var asked = 0
    /// The session this model was made for ended (`endSession`): no ending sends anything more.
    private var sessionEnded = false

    init(cloud: CloudClient, connections: ConnectionsSource? = nil, touchID: TouchIDOnly? = nil, account: AccountClient? = nil,
         sha256: ((Data) -> Data)? = nil) {
        self.cloud = cloud
        self.connections = connections
        self.account = account
        self.sha256 = sha256
        // Touch ID through this sign-in's ending key (`EndingKey`): none, and the phone.
        self.touchID = touchID ?? .system(session: cloud.session)
        refreshRoute()
    }

    /// The session is ending (a sign-out, or the window rebuilt for another session): an ending
    /// on its way, even one whose Touch ID prompt is still open, sends nothing more, as the
    /// iPad's `accountGeneration`.
    func endSession() { sessionEnded = true }

    /// Whether an ending may still send: the session it began in is still this one.
    private var current: Bool { !sessionEnded && !Task.isCancelled }

    /// Where ending a connection is done now (`ConnectionEnding.route`): here, with Touch ID, only
    /// on a Mac whose session key is in the Secure Enclave and that can check Touch ID now; else
    /// on the phone, and this Mac sends nothing. Reads the Keychain and loads the ending key, so
    /// it runs on appear, on the app coming back, after an ending and at each click, never per row.
    private var routeNow: ConnectionEnding.Route {
        guard let source = connections, source.end != nil else { return .phone }
        return ConnectionEnding.route(enclaveKey: source.enclaveKey, biometrics: touchID.available())
    }

    /// Works out `endRoute` again.
    func refreshRoute() {
        let route = routeNow
        if route != endRoute { endRoute = route }
    }

    /// Remove access, Cancel the request or Cancel the sign-in, as the iPad's
    /// `disconnect(grantID:)`: Touch ID with the question's title (`prompt`), then planque's
    /// `DELETE`, then the connections read again. A closed prompt says nothing; a refusal says
    /// `connect.not_disconnected`; a Mac that no longer ends one itself (no ending key now, or
    /// one the system invalidated) says to approve on the phone. `id` is the action's, for its note.
    func disconnect(_ grantID: String, prompt: String, id: String) async {
        guard !ending.contains(id), !sessionEnded else { return }
        refreshRoute()
        guard endRoute == .touchID, let source = connections, let end = source.end else {
            notes[id] = Words.app(ConnectionEnding.phoneLine)
            return
        }
        ending.insert(id)
        notes[id] = nil
        defer {
            ending.remove(id)
            refreshRoute()
        }
        let outcome = await ConnectionEnding.end([grantID], tenant: source.tenant, prompt: prompt, confirm: touchID.confirm, delete: end,
                                                 current: { [weak self] in self?.current ?? false }, Words.app)
        if outcome.stopped { return }
        if !outcome.unconfirmed { await readAgain() }
        notes[id] = ConnectionEnding.disconnectNote(outcome, Words.app)
    }

    /// Clear, as the iPad's `clearRemovedConnections`: of `ids`, only those tafs cloud lists as a
    /// removed taf's with no live Card using them; one Touch ID for all, then planque's `DELETE`
    /// for each, then the connections read again and how it went.
    func clear(_ ids: [String]) async {
        let id = "clear"
        guard !ending.contains(id), !sessionEnded else { return }
        refreshRoute()
        guard endRoute == .touchID, let source = connections, let end = source.end else {
            notes[id] = Words.app(ConnectionEnding.phoneLine)
            return
        }
        let plan = ConnectionEnding.clearPlan(ids, listed: AppConnections.removedListed(removedTafs))
        guard !plan.ending.isEmpty || !plan.keptFor.isEmpty else { return }
        guard !plan.ending.isEmpty else {
            notes[id] = ConnectionEnding.cleared(done: 0, kept: plan.keptFor.count, keptFor: plan.keptFor.flatMap { $0 }, left: 0, Words.app)
            return
        }
        ending.insert(id)
        notes[id] = nil
        defer {
            ending.remove(id)
            refreshRoute()
        }
        let prompt = Words.app.count("connect.clear_removed.title", plan.ending.count)
        let outcome = await ConnectionEnding.end(plan.ending, tenant: source.tenant, prompt: prompt, confirm: touchID.confirm, delete: end,
                                                 current: { [weak self] in self?.current ?? false }, Words.app)
        if outcome.stopped { return }
        if !outcome.unconfirmed { await readAgain() }
        notes[id] = ConnectionEnding.clearNote(outcome, ending: plan.ending.count, keptFor: plan.keptFor, Words.app)
    }

    /// The connections and the removed tafs read again after an ending, as the iPad's
    /// `refreshConnections` and `loadConnectApps`.
    private func readAgain() async {
        if !search.isEmpty { await readConnections() }
        await load()
    }

    /// The Record's first page, read only, when an app's connections open (`AppConnectionsView`): the catalog's own
    /// reads stay as they are.
    func readCalls() async {
        do { calls = try await cloud.record().entries } catch is CancellationError {} catch { calls = [] }
    }

    var yours: [Apps.App] { apps.filter(\.isYours) }
    var discover: [Apps.App] { apps.filter { !$0.isYours } }

    /// Searches from the first page. A slower answer to an older search is dropped.
    func load() async {
        asked += 1
        let mine = asked
        let q = search
        refreshRoute()
        // The account's connections too, as the iPad's `loadConnectApps`, so a connected app
        // lists each one.
        if q.isEmpty { await readConnections() }
        do {
            // This Mac's signed read with it, as the iPad sends it: tafs cloud then names the
            // removed tafs' connections. A fresh one each time: planque takes each once.
            let source = connections
            let proof = await source?.proof()
            let page = try await cloud.apps(q, proof: proof)
            guard mine == asked else { return }
            apps = page.apps
            byKey = false
            removedTafs = page.removedTafs
            removedTafsNote = page.removedTafsNote
            ways = page.ways
            savedSignIns = page.savedSignIns
            show(page)
            openSigningInAgain()
        } catch {
            // A read the system cancelled (the screen's task ended, or a newer read took its place) failed nothing: what's
            // drawn stays, and nothing says "Couldn't load".
            guard mine == asked, !PlanqueEnrolment.cancelled(error) else { return }
            state = .unread(why: NeedsYouModel.why(error))
            // Unread, the Apps tab stays, and nothing opens later on its own.
            signingInAgain = nil
        }
    }

    /// The next page of the same search. A row already listed isn't listed twice.
    func more() async {
        guard let cursor else { return }
        let mine = asked
        let q = search
        do {
            let source = connections
            let proof = await source?.proof()
            let page = try await cloud.apps(q, cursor: cursor, proof: proof)
            guard mine == asked else { return }
            apps = Apps.merged(apps, page.apps)
            show(page)
        } catch {
            guard mine == asked, !PlanqueEnrolment.cancelled(error) else { return }
            state = .unread(why: NeedsYouModel.why(error))
        }
    }

    /// Reads the account's connections from planque. One that can't be read leaves none, and the
    /// page says this Mac doesn't read them.
    func readConnections() async {
        guard let source = connections else { return }
        do {
            let read = try await source.grants()
            grants = read
            readsConnections = true
        } catch {
            grants = []
            readsConnections = false
        }
    }

    private func show(_ page: Apps.Page) {
        cursor = page.nextCursor
        canContinue = cursor != nil
        partial = page.partial
        byKey = byKey || page.byKey
        state = .loaded
    }
}

/// Connect apps: the account's own connections, then the catalog. This screen lists; an
/// app is connected through Coach, where its Card is approved with it, so Connect, Ask Coach,
/// Sign in again and "Not listed? Ask Coach" open Coach. Where no taf can have an app, its
/// Connect is off and "Make one first" says why, over Discover. A connected app's chevron opens
/// its connections (`AppConnectionsView`), where only ending one is done here, with Touch ID.
struct ConnectAppsView: View {
    @Environment(\.words) private var words
    @ObservedObject var model: ConnectAppsModel
    /// The tafs listed, by KIFF agent: a connection's page names the taf it was made for.
    var tafs: [Home.Taf] = []
    /// The tafs on tafs cloud this person manages: a row's button says "Ask Coach" where none
    /// needs the app (`Apps.buttonKey`), as the iPad's `connectFor`.
    var connectable: [Home.Taf] = []
    /// Whoever manages the account's Cards (KIFF's `cards.manage`) sees a connection's actions.
    var managesCards = true
    var openCoach: () -> Void = {}
    /// Ask Coach for one app, or for one not listed (nil): a new Coach conversation with the app's first message in its box,
    /// nothing sent (`CoachModel.askToConnect`). Nil keeps `openCoach`.
    var askCoach: ((String?) -> Void)? = nil
    /// Puts words in Coach's box to edit and send: the Connect sheet's "Connect {app} to {taf}". Coach drafts the
    /// connect card, which the phone approves (docs/connect-apps.md, "How connecting works").
    var handCoach: (String) -> Void = { _ in }
    /// Account › Chrome's model, only where planque offers this person Chromes: the Chrome card's Pair a Chrome opens it.
    var chromes: ChromesModel? = nil
    @State private var pairingChrome = false
    /// "and {count} more" was clicked: every saved sign-in shows.
    @State private var allSites = false
    /// The app whose Connect sheet is open: For, Sign in, Other ways.
    @State private var connecting: Apps.App?

    /// The columns' widths, the same for the headings and every row, as the iPad's
    /// `ConnectColumns`: the app takes the rest, at least 200.
    private static let how: CGFloat = 150
    private static let whose: CGFloat = 130
    private static let status: CGFloat = 230
    private static let gap: CGFloat = 12
    /// The chevron's place at each row's end, past Status, as the iPad's list draws its link's.
    private static let chevron: CGFloat = 14

    var body: some View {
        if let app = model.opened {
            AppConnectionsView(app: app, model: model, tafs: tafs, managesCards: managesCards, gated: model.openedAt.gate,
                               page: model.openedAt.page, pageGated: model.openedAt.pageGate) { model.closeApp() }
                // A Sign in again asked for anew opens the page anew, its action pressed.
                .id(model.openedAt)
        } else {
            list
        }
    }

    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    ScreenTitle(title: words.line("connect.apps.title"), size: 34, rounded: false)
                    Spacer()
                    // Search sits at the top right, as on the iPad, for the apps only.
                    if model.tab == .apps { search }
                }
                .padding(.top, 40)
                tabs
                switch model.state {
                case .loading:
                    ProgressView().controlSize(.small)
                case .unread(let why):
                    Text(words.line("home.couldnt_load_from_kiff")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.no)
                    Text(verbatim: why).font(.system(size: 13)).foregroundColor(Theme.soft)
                    Button(words.line("common.try_again")) { Task { await model.load() } }
                case .loaded where model.tab == .browsers:
                    browsers
                case .loaded:
                    appsTab
                }
            }
            .padding(.horizontal, Look.inset)
            .padding(.bottom, Look.inset)
            .pageColumn(.lists)
        }
        .background(Theme.background)
        .task { await model.load() }
        // Sign in again: planque's live view, in a sheet, until Close; then the list is read again.
        .sheet(isPresented: $pairingChrome) {
            if let chromes {
                VStack(spacing: 0) {
                    HStack { Spacer(); Button(words.line("common.done")) { pairingChrome = false }.keyboardShortcut(.cancelAction) }.padding(12)
                    ChromesView(model: chromes)
                }
                .frame(minWidth: 520, minHeight: 420)
                // A sheet doesn't take the window's words on its own: passed in, as every other sheet does.
                .environment(\.words, words)
            }
        }
        .sheet(item: $connecting) { app in
            ConnectSheet(app: app, tafs: Apps.connectable(connectable, needed: app.neededBy),
                         goOn: { taf, way in
                             connecting = nil
                             // Coach is told the way the person clicked, so it drafts that one's card.
                             handCoach([words("connect.prompt.connect", ["vendor": app.name, "agent": taf.name]), way].joined(separator: " · "))
                         }, cancel: { connecting = nil })
                .environment(\.words, words)
        }
        .sheet(item: $model.watching) { watched in
            if let start = model.startWatch, let frame = model.watchFrame {
                RunWatchSheet(grant: watched.id, start: start, frame: frame)
            }
        }
        .sheet(item: $model.signInView) { open in
            SiteSignInSheet(view: open.view) { Task { await model.signInClosed() } }
                .environment(\.words, words)
        }
        // Touch ID may have changed while away (a finger added, Touch ID locked): the route again.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.refreshRoute() }
    }

    private var search: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundColor(Theme.soft)
            TextField(words.line("connect.apps.search"), text: $model.search).textFieldStyle(.plain).font(.system(size: 14))
                .onSubmit { Task { await model.load() } }
        }
        .padding(.horizontal, 14).frame(width: 240, height: 36)
        .background(Capsule().fill(Theme.panel)).overlay(Capsule().stroke(Theme.line))
    }

    /// Apps and Browsers, each with its line under it.
    private var tabs: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("", selection: $model.tab) {
                Text(words.line("connect.v2.apps")).tag(ConnectAppsModel.Tab.apps)
                Text(words.line("connect.v2.browsers")).tag(ConnectAppsModel.Tab.browsers)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 260)
            Text(words.line(model.tab == .apps ? "connect.v2.apps_subtitle" : "connect.v2.browsers_subtitle"))
                .font(.system(size: 13)).foregroundColor(Theme.soft)
        }
    }

    /// Where the account's tafs browse: the cloud browser and the owner's Chrome, each in tafs cloud's words, before
    /// any browser connection exists too; then every saved sign-in, the cloud browser's, as the iPad's
    /// `BrowserWaysSections`: under its title, or after the ways when tafs cloud sent no cloud way.
    @ViewBuilder private var browsers: some View {
        if !model.ways.isEmpty {
            HStack(alignment: .top, spacing: 14) {
                // No Chrome paired, where Chromes are offered: the Chrome card's Pair a Chrome opens Account › Chrome.
                ForEach(model.ways) { way in
                    WayCard(way: way, pair: way.leadsToPairing(chromesRead: chromes?.chromes?.count) && chromes != nil ? { pairingChrome = true } : nil,
                            unread: way.way == "chrome" && chromes?.unread == true ? chromes?.error : nil,
                            tryAgain: { await chromes?.load() })
                }
            }
            .padding(.top, 8)
        }
        if !model.savedSignIns.isEmpty { sites }
    }

    /// The saved sign-ins, each with its health, Watch the run and Sign in again (`SavedSignIns`): the first
    /// `BrowserWays.sitesShown`, then "and {count} more", which opens the rest in place.
    private var sites: some View {
        let all = model.savedSignIns
        let cloud = BrowserWays.sitesAfterWays(model.ways) ? nil : model.ways.first { $0.way == "cloud" }
        return VStack(alignment: .leading, spacing: 8) {
            if let cloud {
                Text(verbatim: cloud.words.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft)
            }
            SavedSignIns(signIns: BrowserWays.shown(all, all: allSites), model: model, inset: 0)
            if let more = BrowserWays.more(all.count, all: allSites) {
                Button(words.lineCount("connect.v2.more_sites", more)) { allSites = true }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.amberText)
                    .accessibilityIdentifier("connect.sites.more")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Look.panelRadius).fill(Theme.panel))
        .accessibilityIdentifier("connect.sites")
    }

    @ViewBuilder private var appsTab: some View {
        if model.apps.isEmpty, !model.partial {
            Text(words.line("connect.apps.none")).font(.system(size: 14)).foregroundColor(Theme.soft)
        }
        // Why apps connect through Coach: once, for every app, above the rows, while not searching, as on Android and the iPad.
        if !model.apps.isEmpty, model.search.isEmpty {
            Text(words.line("connect.apps.why_through_coach")).font(.system(size: 13)).foregroundColor(Theme.soft)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("connect.why_through_coach")
        }
        if !model.yours.isEmpty {
            heading(words("connect.apps.yours"))
            panel {
                columns
                ForEach(model.yours) { app in
                    Rectangle().fill(Theme.line).frame(height: 1)
                    row(app, yours: true)
                }
            }
        }
        if !model.discover.isEmpty {
            heading(words("connect.apps.discover"))
            panel {
                // Connecting needs a taf: said over the apps to connect, never over Yours.
                if Apps.saysMakeATaf(discover: model.discover, forTaf: false, connectable: connectable) {
                    Text(words.line("connect.apps_connect_taf_make_one")).font(.system(size: 13)).foregroundColor(Theme.dim)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
                }
                // The headings sit over Discover when there is no Yours above it.
                if model.yours.isEmpty { columns }
                ForEach(model.discover) { app in
                    // A line between rows, and under the headings when they are here.
                    if model.yours.isEmpty || app.id != model.discover.first?.id { Rectangle().fill(Theme.line).frame(height: 1) }
                    row(app, yours: false)
                }
            }
        }
        if model.canContinue {
            Button(words.line("connect.apps.more")) { Task { await model.more() } }
                .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
        }
        // Only when Coach can connect an app that isn't listed, as on the iPad.
        if model.byKey {
            Button(words.line("connect.apps.not_listed")) { askCoach.map { $0(nil) } ?? openCoach() }
                .buttonStyle(.plain).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
        }
    }


    private func heading(_ text: String) -> some View {
        Text(text).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.soft).padding(.top, 10).padding(.leading, 18)
    }

    private func column(_ text: String) -> some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.dim)
    }

    private var columns: some View {
        HStack(spacing: Self.gap) {
            column(words("connect.apps.column_app")).frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
            column(words("connect.apps.column_how")).frame(width: Self.how, alignment: .leading)
            column(words("connect.apps.column_whose")).frame(width: Self.whose, alignment: .leading)
            column(words("connect.apps.column_status")).frame(width: Self.status, alignment: .leading)
            Color.clear.frame(width: Self.chevron, height: 1)
        }
        .padding(.vertical, 12)
    }

    private func panel<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0, content: content)
            .padding(.horizontal, 18).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: Look.panelRadius).fill(Theme.panel))
    }

    /// One app, in the iPad's columns: its name, how it connects, whose it is, its status.
    private func row(_ app: Apps.App, yours: Bool) -> some View {
        let setup = app.state == "needs_setup"
        return HStack(alignment: .center, spacing: Self.gap) {
            HStack(spacing: 10) {
                // The app's own icon, only when tafs cloud sends one; nothing in its place otherwise.
                // Read from tafs cloud through `AppLogos` (docs/connections.md › Logos).
                if app.logo != nil { AppLogo(logo: app.logo, side: 24, holdsPlace: true) }
                VStack(alignment: .leading, spacing: 2) {
                    // An app an operator sets up first is named in the soft colour, as on the iPad.
                    Text(verbatim: app.name).font(.system(size: 16, weight: .semibold)).foregroundColor(setup ? Theme.soft : Theme.ink)
                    if let subtitle = app.subtitle { Text(verbatim: subtitle).font(.system(size: 13)).foregroundColor(Theme.soft).lineLimit(2) }
                    // A browser connection says which way it works, in tafs cloud's words.
                    if yours, let way = app.wayWords {
                        Text(verbatim: "\(way.title) · \(way.line)").font(.system(size: 12)).foregroundColor(Theme.soft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("connect.way")
                    }
                }
            }
            .frame(minWidth: 200, maxWidth: .infinity, alignment: .leading)
            Text(words.line(app.howKey)).font(.system(size: 14)).foregroundColor(Theme.soft)
                .frame(width: Self.how, alignment: .leading)
            Text(verbatim: yours ? (app.whose ?? "") : "").font(.system(size: 14)).foregroundColor(Theme.soft)
                .frame(width: Self.whose, alignment: .leading)
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    statusWords(app, yours: yours, setup: setup)
                    // With words beside it, the button goes under them, at the trailing edge, so a long label
                    // ("Volver a iniciar sesión", "Preguntar a Coach") never squeezes the status (the iPad's
                    // `BesideOrUnder`, Windows' `ButtonUnder`).
                    if Self.buttonUnder(app, yours: yours, setup: setup) {
                        trailing(app).frame(maxWidth: .infinity, alignment: .trailing).padding(.top, 4)
                    }
                }
                if !Self.buttonUnder(app, yours: yours, setup: setup) {
                    Spacer(minLength: 4)
                    trailing(app)
                }
            }
            .frame(width: Self.status, alignment: .leading)
            chevron(app)
        }
        .frame(minHeight: 52)
        .padding(.vertical, 8)
        // A connected app opens its connections from anywhere on its row, as the iPad's link.
        .contentShape(Rectangle())
        .onTapGesture { if app.opensConnections { model.opened = app } }
        .accessibilityElement(children: .contain)
    }

    /// The Status column's words, as the iPad's: Sign in again, Connected, an operator's setup line, and which tafs use it.
    @ViewBuilder private func statusWords(_ app: Apps.App, yours: Bool, setup: Bool) -> some View {
        if let needs = app.needs {
            // Who waits on this person's sign-in, in tafs cloud's words ("2 tafs need you to sign in"): the row opens the
            // app's page, where each has its own Sign in again.
            Text(verbatim: needs.words).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("connect.row.needs")
        } else if app.needsReconnect {
            Text(words.line("connect.sign_in_again")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                .fixedSize(horizontal: false, vertical: true)
        } else if app.isSignedIn {
            // Where it stands and what's next, in the shared words, with who uses it under it (`used_by_words`). From a tafs
            // cloud before that: its line without how it connects, which is its own column here, so "Sign in" shows once.
            Text(verbatim: app.usedByWords != nil ? words.line("connect.signed_in_row") : Self.statusLine(app.line) ?? words.line("connect.signed_in_row"))
                .font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.amberText)
                .fixedSize(horizontal: false, vertical: true)
        } else if app.isYours {
            Text(words.line("connect.status.connected")).font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
        } else if setup, let line = app.words {
            // For an app an operator sets up first: tafs cloud's own line, in its status.
            Text(verbatim: line).font(.system(size: 13)).foregroundColor(Theme.soft).lineLimit(2)
        }
        // Who uses one of the account's own, under its status: tafs cloud's words when it sends them (nothing when it sends
        // ""), else the tafs it names.
        if yours, let usage = app.usageWords {
            Text(verbatim: usage).font(.system(size: 12)).foregroundColor(Theme.dim).lineLimit(2)
        } else if yours, app.usedByWords == nil, !app.usedBy.isEmpty {
            Text(words.line("connect.apps.used_by", ["tafs": words.list(app.usedBy)])).font(.system(size: 12)).foregroundColor(Theme.dim).lineLimit(2)
        }
    }

    /// tafs cloud's line for the Status column: without its first part, how it connects, which the How it connects
    /// column already shows ("Sign in · Signed in · Not used by any taf" → "Signed in · Not used by any taf"). Nil when
    /// there's no line, or nothing after that part.
    static func statusLine(_ line: String?) -> String? {
        guard let parts = line?.components(separatedBy: " · "), parts.count > 1 else { return nil }
        return parts.dropFirst().joined(separator: " · ")
    }

    /// Whether the row's button goes under its status words: it has a button (Connect, Sign in again, Ask Coach) and
    /// words beside it. A check mark, or a button alone, stays beside.
    static func buttonUnder(_ app: Apps.App, yours: Bool, setup: Bool) -> Bool {
        let button = !app.needsSetup && !app.isConnected && !app.isSignedIn
        let worded = app.needsReconnect || app.isYours || (setup && app.words != nil)
            || (yours && (app.usageWords != nil || (app.usedByWords == nil && !app.usedBy.isEmpty)))
        return button && worded
    }

    /// The row's end, as the iPad's `trailing`: a green check for a connected app; nothing for
    /// one an operator sets up first; else its button, as wide as its words, in the iPad's words
    /// (`Apps.buttonKey`: "Ask Coach" where no taf needs it, else Sign in again or Connect),
    /// which opens Coach.
    @ViewBuilder private func trailing(_ app: Apps.App) -> some View {
        if app.needsSetup || app.isSignedIn || app.needs != nil {
            // A sign-in still to finish has no Connect: its connections open (the chevron), where it's removed.
            EmptyView()
        } else if app.isConnected {
            Image(systemName: "checkmark").font(.system(size: 14, weight: .semibold)).foregroundColor(Theme.ok)
                .accessibilityLabel(words.line("connect.status.connected"))
        } else {
            // A taf to pick: the Connect sheet. No taf needs it: Coach sets one up, as before.
            Button { Apps.route(app, connectable: connectable) == .ask ? (connecting = app) : (askCoach.map { $0(app.name) } ?? openCoach()) } label: {
                Text(words.line(Apps.buttonKey(app, connectable: connectable))).padding(.horizontal, 16)
            }
            .buttonStyle(OutlineButtonStyle())
            .fixedSize()
            // No taf can have it: Connect is off, and "Make one first" over Discover says why.
            .disabled(Apps.route(app, connectable: connectable) == .noTaf)
        }
    }

    /// The chevron of an app whose connections open ("Your {app} connections"), as the iPad's link
    /// (`AppConnections.opens`): connected, or holding a connection on this account.
    @ViewBuilder private func chevron(_ app: Apps.App) -> some View {
        if AppConnections.opens(app, in: model.grants) {
            Button { model.opened = app } label: {
                Image(systemName: "chevron.forward").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.soft)
                    .frame(width: Self.chevron, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(words.line("connect.apps.your_connections", ["app": app.name]))
        } else {
            Color.clear.frame(width: Self.chevron, height: 1)
        }
    }
}


/// One of the two ways a taf uses websites (browser batch 2, frame 1a): its title, the line that says what the owner gets,
/// its two facts, and its state on this account, every word tafs cloud's.
struct WayCard: View {
    @Environment(\.words) private var words
    let way: BrowserWays.Way
    /// Opens Account › Chrome to pair one: only on the Chrome card, with none paired, where Chromes are offered.
    var pair: (() -> Void)? = nil
    /// The Chrome list's first read failed: why (`common.could_not_read_why`), and Try again, as Android's card.
    var unread: String? = nil
    var tryAgain: () async -> Void = {}

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: way.way == "cloud" ? "cloud" : "globe")
                .font(.system(size: 16, weight: .semibold)).foregroundColor(Theme.ink)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.soft.opacity(0.1)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: way.words.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Theme.ink)
                Text(verbatim: way.words.line).font(.system(size: 13, weight: .semibold)).foregroundColor(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(way.words.facts, id: \.self) { fact in
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Circle().fill(Theme.dim.opacity(0.6)).frame(width: 4, height: 4).accessibilityHidden(true)
                        Text(verbatim: fact).font(.system(size: 12.5)).foregroundColor(Theme.soft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let status = way.words.status {
                    Text(verbatim: status).font(.system(size: 12)).foregroundColor(Theme.soft)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(Capsule().fill(Theme.soft.opacity(0.1)))
                        .padding(.top, 4)
                }
                // Not offered on this account: tafs cloud's reason, where Connect would be.
                if let reason = way.notOffered {
                    Text(verbatim: reason).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.soft)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                        .accessibilityIdentifier("connect.way.reason." + way.way)
                }
                if let unread {
                    Text(verbatim: unread).font(.system(size: 13)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                    Button(words.line("common.try_again")) { Task { await tryAgain() } }.buttonStyle(OutlineButtonStyle())
                        .accessibilityIdentifier("connect.way.chrome-try-again")
                }
                if let pair {
                    Button(words.line("chrome.pair"), action: pair).buttonStyle(OutlineButtonStyle()).padding(.top, 6)
                        .accessibilityIdentifier("connect.way.pair-chrome")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Theme.line))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("connect.way.\(way.way)")
    }
}

/// A cloud browser connection's saved sign-ins (browser batch 2, frame 2c): each site with its health line in tafs cloud's
/// words, amber when it needs the owner soon and red when it stopped, and Why? with how tafs knows.
struct SavedSignIns: View {
    @Environment(\.words) private var appWords
    let signIns: [BrowserWays.SavedSignIn]
    @ObservedObject var model: ConnectAppsModel
    /// How far in the rows start: under a row, past its logo; in their own panel, none.
    var inset: CGFloat = 34
    @State private var why: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(signIns) { site in siteRow(site) }
        }
        .padding(.leading, inset).padding(.bottom, inset > 0 ? 10 : 0)
    }

    /// A site's first two letters, upper-cased ("supplier-portal.example" is "SP"): its first word's, then its second's.
    static func initials(_ site: String) -> String {
        let name = site.split(separator: ".").first.map(String.init) ?? site
        let words = name.split(whereSeparator: { $0 == "-" || $0 == "_" }).filter { !$0.isEmpty }
        let letters = words.count > 1 ? words.prefix(2).compactMap(\.first) : Array(name.prefix(2))
        return String(letters).uppercased()
    }

    @ViewBuilder private func siteRow(_ site: BrowserWays.SavedSignIn) -> some View {
        HStack(alignment: .center, spacing: 10) {
            // The site's tile, as the frames draw it: its first letters, never words.
            Text(verbatim: Self.initials(site.site)).font(.system(size: 11, weight: .bold)).foregroundColor(Theme.soft)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Theme.soft.opacity(0.1)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: site.site).font(.system(size: 13, weight: .medium)).foregroundColor(Theme.ink)
                // tafs cloud's health line, and who uses it beside it ("used by Month end"), as one line.
                // Both in the health's tone, as frame 2c; Why? after them.
                HStack(spacing: 4) {
                    if let health = site.health { healthLine(health, site: site.site, usedBy: site.usedByWords) }
                    else if let used = site.usedByWords { Text(verbatim: used).font(.system(size: 12.5)).foregroundColor(Theme.soft) }
                }
            }
            Spacer(minLength: 8)
            // Sign in again, tafs cloud's words: on every saved sign-in it offers, so a sign-in can be refreshed before it
            // breaks; in the accent when it needs the owner.
            // Watch the run: a saved sign-in is a hosted browser connection's, and planque answers its owner alone.
            if model.startWatch != nil, model.watchFrame != nil {
                Button(appWords.line("watch_run.open")) { model.watching = WatchedGrant(id: site.grant) }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.soft)
                    .accessibilityIdentifier("connect.site.watch")
            }
            if let title = site.signIn, model.siteSignIn != nil {
                Button(title) { Task { await model.signIn(site) } }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(site.health?.asksToSignIn == true ? Theme.amberText : Theme.soft)
                    .accessibilityIdentifier("connect.site.sign_in")
            }
        }
        .accessibilityElement(children: .contain)
        if let problem = model.signInProblem[site.id] {
            Text(verbatim: problem).font(.system(size: 12)).foregroundColor(Theme.no).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func healthLine(_ health: BrowserWays.Health, site: String, usedBy: String? = nil) -> some View {
        Text(verbatim: health.words.line + (usedBy.map { " · " + $0 } ?? "")).font(.system(size: 12.5)).foregroundColor(color(health.tone))
            .accessibilityIdentifier("connect.site.health")
        if let reason = health.words.why { whyButton(reason, site: site) }
    }

    private func whyButton(_ reason: String, site: String) -> some View {
        let shown = Binding<Bool>(get: { why == site }, set: { if !$0 { why = nil } })
        return Button { why = why == site ? nil : site } label: {
            Image(systemName: "info.circle").font(.system(size: 12)).foregroundColor(Theme.soft)
        }
        .buttonStyle(.plain)
        .help(reason)
        .accessibilityLabel(Text(verbatim: reason))
        .popover(isPresented: shown) {
            Text(verbatim: reason).font(.system(size: 13)).foregroundColor(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
    }

    private func color(_ tone: BrowserWays.Health.Tone) -> Color {
        switch tone {
        case .plain: return Theme.soft
        case .soon: return Theme.amberText
        case .stopped: return Theme.no
        }
    }
}

/// The connection whose run is being watched, by its grant.
struct WatchedGrant: Identifiable, Equatable { let id: String }
