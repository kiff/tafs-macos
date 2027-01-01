import CryptoKit
import SwiftUI

/// The window of a signed-in Mac: the sidebar, with each built screen in its place.
struct SignedInView: View {
    /// Whether the app is in front: back in front, the lists are read again.
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.words) private var words
    /// The one dictation for the signed-in app, as the iPad's `AppModel.dictation`
    /// (AppModel.swift:260): Coach's and each taf's chat share it, so only one listens.
    @StateObject private var dictation = Dictation()
    /// The photo opened over the window, from a chat or the tray (`PhotoLayer`).
    @StateObject private var photoViewing = PhotoViewing()
    @StateObject private var needsYou: NeedsYouModel
    /// "Your brief", in Needs you's place once tafs cloud serves it.
    @StateObject private var brief: BriefModel
    @StateObject private var devices: DevicesModel
    @StateObject private var people: PeopleModel
    @StateObject private var accountHalt: HaltModel
    @StateObject private var exportChats: ExportChatsModel
    @StateObject private var dataExport: DataExportModel
    /// Files, the account's: Account's row opens them.
    @StateObject private var files: FilesModel
    /// Talk with a taf (kiff/tafs docs/voice.md): calls, consent A and their refusals, as the iPhone's `VoiceCalls`.
    @StateObject private var voice: VoiceCalls
    /// Account › Brand: the account's brand kit, read from tafs cloud.
    @StateObject private var brand: BrandModel
    /// Account › Chrome, on planque's safe routes.
    @StateObject private var chromes: ChromesModel
    @StateObject private var accountModel: AccountModel
    @StateObject private var record: RecordModel
    @StateObject private var overview: OverviewModel
    @StateObject private var calendar: CalendarModel
    @StateObject private var usage: UsageModel
    @StateObject private var connect: ConnectAppsModel
    /// Run now for every taf, kept while signed in, as the iPad's app model keeps it.
    @StateObject private var runs: RunNowModel
    @StateObject private var coach: CoachModel
    /// Coach mode over the window, as the iPad's `CoachPanel`: open or not, its width and ⤢.
    @StateObject private var panel = CoachPanelModel()
    @StateObject private var alerts: AlertsModel
    /// The screen under Coach: Coach opens over it, never in its place.
    @State private var selection: Screen = .overview
    /// The taf whose page is open, by its agent, and its chat.
    @State private var openTaf: String?
    /// The `ask_taf` cards already opened, by id: their words went into the box once.
    @State private var askTafOpened: Set<String> = []
    /// Why tafs cloud couldn't stop alerting this Mac at sign-out: the question that stops it (PUSH=1 builds).
    @State private var alertsLeftOn: String?
    /// KIFF didn't end this Mac's session at sign-out (a refusal, a failure, or no answer): still signed in, with why.
    @State private var notSignedOut: String?
    /// Sign out asked with something still waiting for the internet: it would be lost, so it's asked once (`WaitingAnywhere`).
    @State private var signOutLosesWaiting = false
    /// A discard tafs cloud refused while KIFF still held Cards in force: those Cards, by agent, revoked on the next try.
    @State private var discardCardsLeft: [String: [String]] = [:]
    @State private var tafChat: CoachModel?
    /// Each taf's chat, kept for the session: its box and its tray stay when another conversation opens, and are there
    /// again when its page comes back, as the iPad keeps them in its model (the owner, on 1.3.7). Signing out ends them.
    @State private var tafChats: [String: CoachModel] = [:]
    /// After an approval went back to the chat that asked: how many more need you, once, at the chat's top (`MoreNeedYouPill`).
    @State private var moreNeedYou: Int?
    @State private var tafPages: TafPagesModel?
    /// What this person may do with each taf, as KIFF says, by KIFF agent.
    @State private var access: [String: Access] = [:]
    /// A job's sheet, from the strip; the gallery, and what was chosen in it, acted on once it
    /// has closed (HomeSplitView.swift:86-90).
    @State private var openRecipe: Recipes.Recipe?
    @State private var showingGallery: GalleryMode?
    @State private var galleryChoice: GalleryChoice?
    /// Each taf's doors, one model per taf, as the iPad's `doors(for:)`.
    @StateObject private var doorModels = DoorModels()
    /// The tab a taf's page opens on.
    @State private var tafTab: TafView.Tab = .chat
    private let cloud: CloudClient
    private let streamer: LineStream?
    @State private var announced = Announced()
    private let notifier = Notifier()
    private let account: AccountClient
    private let signedOut: () -> Void
    private let addThisMac: () -> Void
    /// This Mac's device key is a software key: pairing it again with the phone gives no more.
    private let softwareKey: Bool
    private let route: ApprovalRoute
    /// The sample is open (`Sample`, `SampleTransport`): Account says so, and Clear the sample leaves it.
    private let inSample: Bool
    /// The sample's next round (`SampleTransport.playNext`); nil outside the sample.
    private let playNextSample: (() -> Bool)?
    /// This Mac's device key, its public half (SPKI DER), for planque's enrolment.
    private let deviceKey: Data
    /// The credential of the security key that goes with this Mac (`SecurityKeyStore`), if any.
    private let securityKey: Data?
    /// The PIN sheet, while the security key is asked.
    @State private var pinSheet: PINSheetModel?
    /// What's read again while the window is open, and when (`WindowReads`, tafs docs/scale.md).
    @State private var reads = WindowReads()

    /// planque, for the Setup read's proof: kept for this session, with this device's id once
    /// read, as the iPad's `planque` (its `deviceID` and `deviceLoader`).
    @State private var planque: PlanqueClient

    init(account: AccountClient, cloud: CloudClient, route: ApprovalRoute, streamer: LineStream? = nil, signedOut: @escaping () -> Void,
         addThisMac: @escaping () -> Void = {}, softwareKey: Bool = false, deviceKey: Data = Data(), securityKey: Data? = nil,
         startOn: Screen = .overview, inSample: Bool = false, playNextSample: (() -> Bool)? = nil) {
        self.account = account
        _selection = State(initialValue: startOn)
        let planque = PlanqueClient()
        // As the iPad's `deviceLoader` (AppModel.swift:490-493): only a session with a key,
        // KIFF's `this_device`.
        planque.deviceLoader = { [account] in
            guard account.signMessage != nil else { return nil }
            return try? await account.thisDeviceID()
        }
        _planque = State(initialValue: planque)
        self.cloud = cloud
        self.streamer = streamer
        self.signedOut = signedOut
        self.addThisMac = addThisMac
        self.softwareKey = softwareKey
        self.deviceKey = deviceKey
        self.securityKey = securityKey
        self.route = route
        self.inSample = inSample
        self.playNextSample = playNextSample
        _brief = StateObject(wrappedValue: BriefModel(cloud: cloud))
        _devices = StateObject(wrappedValue: DevicesModel(account: account))
        _people = StateObject(wrappedValue: PeopleModel(account: account))
        _accountHalt = StateObject(wrappedValue: HaltModel(cloud: cloud, taf: nil))
        _exportChats = StateObject(wrappedValue: ExportChatsModel(cloud: cloud))
        // Download my data: planque's export reads signed by the device key with no prompt (they read, they grant
        // nothing), as the iPhone's `exportProofs`; nil when this Mac can't sign for planque.
        _dataExport = StateObject(wrappedValue: DataExportModel(cloud: cloud, proofs: { [account, planque] wholeAccount in
            guard let sign = account.signMessage else { return nil }
            planque.tenant = account.session.tenant
            return try? await planque.exportProofs(account: wholeAccount, signedBy: sign)
        }))
        _files = StateObject(wrappedValue: FilesModel(cloud: cloud))
        _voice = StateObject(wrappedValue: VoiceCalls(cloud: { cloud }))
        _brand = StateObject(wrappedValue: BrandModel(cloud: cloud))
        // Account › Chrome: planque's safe routes, each signed by the device key for that one request; the enrolment's
        // armed signer is never used for them (`PlanqueClient.Safe`).
        let safePlanque = { [account, planque] () -> PlanqueClient in
            planque.tenant = account.session.tenant
            if planque.transport == nil { planque.transport = NetworkTransport(base: URL(string: PlanqueClient.baseURL)!) }
            return planque
        }
        _chromes = StateObject(wrappedValue: ChromesModel(read: { [account] in
            guard let sign = account.signMessage else { return nil }
            return try await safePlanque().chromes(signedBy: sign)
        }, unpair: { [account] id in
            guard let sign = account.signMessage else { throw PlanqueClient.PlanqueError.notSigning }
            _ = try await safePlanque().safe(.unpairChrome(id), signedBy: sign)
        }))
        _accountModel = StateObject(wrappedValue: AccountModel(account: account, cloud: cloud))
        _record = StateObject(wrappedValue: RecordModel(cloud: cloud, account: account))
        // The list last read shows in the first frame, as the iPad's remembered list.
        // The list last read is kept for the next launch, but never the sample's: nothing of it is kept.
        _overview = StateObject(wrappedValue: OverviewModel(cloud: cloud, remembered: inSample ? nil : .standard))
        _calendar = StateObject(wrappedValue: CalendarModel(cloud: cloud))
        _usage = StateObject(wrappedValue: UsageModel(cloud: cloud, account: account))
        _connect = StateObject(wrappedValue: ConnectAppsModel(cloud: cloud, connections: ConnectionsSource(account: account, planque: planque, transport: NetworkTransport(base: URL(string: PlanqueClient.baseURL)!)),
                                                                    account: account, sha256: PasskeyCrypto.sha256))
        _runs = StateObject(wrappedValue: RunNowModel(cloud: cloud))
        // Coach's thread is read with this device's planque proof, as the iPad's `loadSetupThread`, so
        // tafs cloud marks its approval and sign-in cards (`wider`). Signed with no prompt: it reads only.
        let coachProof: () async -> String? = { [account, planque] in
            guard let sign = account.signMessage else { return nil }
            planque.tenant = account.session.tenant
            return try? await planque.grantsReadProof(signedBy: sign)
        }
        _coach = StateObject(wrappedValue: CoachModel(cloud: cloud, streamer: streamer, proof: coachProof))
        // Set aside sends the same read of this device's connections, as the iPad's `setAsideCoach`.
        _needsYou = StateObject(wrappedValue: NeedsYouModel(account: account, route: route, cloud: cloud, proof: coachProof))
        // Alerts are kept per account, as the iPad keys them by tenant.
        _alerts = StateObject(wrappedValue: AlertsModel(account: account.session.tenant, inSample: inSample,
                                                        push: inSample ? nil : PushSync.mac(cloud: cloud, account: account)))
    }

    var body: some View {
        // Coach over the window's screen, as the iPad's Coach mode: the screen stays in view.
        CoachPanelHost(panel: panel, leading: ShellView.sidebarWidth) { shell } coach: { coachPanel }
        // A photo opened from any chat or tray, over the whole window and never a window of its own.
        .overlay { PhotoLayer(viewing: photoViewing, timeZone: accountModel.me?.timeZone) }
        .environment(\.photoViewing, photoViewing)
        .frame(minWidth: ShellView.minimumSize.width, minHeight: ShellView.minimumSize.height)
        .sheet(item: $pinSheet) { model in
            PINSheet(model: model).environment(\.words, words)
        }
        .sheet(item: $openRecipe) { recipe in
            RecipeSheet(recipe: recipe, recipes: overview.sheetRecipes(for: recipe), canHand: mayUseCoach,
                        sampleLabel: overview.gallery?.sampleLabel, close: { openRecipe = nil }) {
                openRecipe = nil
                handToCoach(recipe)
            }
            .environment(\.words, words)
        }
        .sheet(item: $showingGallery, onDismiss: actOnGalleryChoice) { mode in
            if let gallery = overview.gallery {
                RecipeGallerySheet(gallery: gallery, mode: mode, labels: overview.recipes?.labels, canHand: mayUseCoach,
                                   choose: { galleryChoice = $0; showingGallery = nil }, close: { showingGallery = nil })
                    .environment(\.words, words)
            }
        }
        // The first pages' way out, Skip or Talk to Coach: Coach's own box, open on every device (`FirstPagesView`).
        .onReceive(NotificationCenter.default.publisher(for: .tafsOpenCoach)) { _ in openCoach() }
        .onAppear {
            notifier.opened = { selection = .needsYou }
            // tafs cloud's push with tafs open (`PUSH=1` builds): the brief, or what needs the person, read again.
            notifier.pushed = { brief in Task { if brief { await self.brief.load() } else { await needsYou.load() } } }
            notifier.listen()
            PushToken.shared.heldChanged = { Task { await needsYou.load() } }
            // An answer KIFF took is counted off at once: Home is read again, so the badge drops with the call.
            needsYou.readHomeAgain = { await readTafs() }
            notifier.account = account.session.tenant
            notifier.sample = inSample
            LaunchClock.mark("first window")
        }
        // A screen chosen from elsewhere (a notification) closes it too. Coach, over it, stays.
        .onChange(of: selection) { _ in openTaf = nil }
        // Who is signed in is read once, whatever screen is open.
        .task {
            // The account's part of Download my data goes only to whom KIFF lets export the account.
            dataExport.exportsAccount = { [accountModel] in accountModel.me?.capabilities?.contains("account.export") ?? false }
            // KIFF's account part: an admin's click signs KIFF's export with the device key, a view-only session's too.
            dataExport.signRequest = account.sign
            await accountModel.load()
            // What's new on the AI-data consent, for a yes still counted at an earlier version: asked once, at launch.
            if !inSample { await accountModel.askConsentUpgrade() }
        }
        // The consent's screen, from Account's AI use row or asked at launch: one sheet, on whatever screen is open.
        .sheet(item: Binding(get: { accountModel.consentAsked }, set: { if $0 == nil { accountModel.notNowAI() } })) { consent in
            AIConsentSheet(model: accountModel, consent: consent).environment(\.words, words)
        }
        // Alerts with tafs closed, in a build made with PUSH=1: this Mac's token given again at each launch while alerts are on.
        .task { await alerts.syncPush(again: true) }
        // KIFF's alert target is asked for only by someone who answers held calls (`AlertsModel.answersHolds`).
        .onChange(of: accountModel.me?.answersHolds) { alerts.answersHolds = $0 }
        // Account's Chrome row shows once planque lists Chromes: read once with the window.
        .task { await chromes.load() }
        .task { await brand.load() }
        .task { await voice.load() }
        // Signing another device out is approved by this Mac's security key, when it has one (kiff/cloud#96).
        .onAppear {
            devices.approveWithKey = approveWithKey
            // Adding someone to a group, or changing their role, on the security key (group changes step B).
            people.approveWithKey = approveWithKey
            accountModel.approveWithKey = approveWithKey
            accountHalt.approveWithKey = approveWithKey
            // A brand kit is signed on the security key or this Mac's passkey (Account › Brand).
            brand.approveWithKey = approveWithKey
            // A reported payment halts its taf: the list is read again.
            record.halted = { await readTafs() }
            // Sign in again and Watch the run are planque's routine routes (`RoutineCall`): inside a window this Mac's
            // security key opens, the device key signing in it, else on the phone. Never the device key alone.
            let routine: (PlanqueClient.Safe, String) async throws -> Data = { [account, accountModel, safePlanque, approveWithKey] route, title in
                guard let sign = account.signMessage else { throw PlanqueClient.PlanqueError.notSigning }
                let way = RoutineWay.of(approvalMode: accountModel.me?.approvalMode, keyStore: account.keyStore,
                                        hasApprovalKey: false, hasSecurityKey: approveWithKey != nil)
                return try await RoutineCall.run(route, way: way, planque: safePlanque, approvalKey: nil, openWindow: {
                    guard let approveWithKey else { throw ApproveOnPhone() }
                    let device = try? await account.thisDeviceID()
                    let act = KeyAct.openWindow(device: device, nonce: Signing.nonce(), expires: KIFFMessage.time(Date().addingTimeInterval(300)))
                    guard let window = KeyAct.openedWindow(try await approveWithKey(act, title)) else { throw KIFFError.unreadable }
                    return window
                }, deviceKey: sign)
            }
            // Sign in again on a cloud connection's saved sign-in, in Connect apps and Needs you: planque's live view,
            // asked for fresh each time.
            let siteSignIn: (String) async throws -> SiteSignInView = { [routine, words] grant in
                let data = try await routine(.siteSignIn(grant: grant), words("connect.sign_in_again"))
                return try JSONDecoder().decode(SiteSignInView.self, from: data)
            }
            connect.siteSignIn = siteSignIn
            // Watch the run on a hosted browser connection: the link asked for as Sign in again is, then planque's unsigned polls.
            connect.startWatch = { [routine, safePlanque, words] grant in
                let data = try await routine(.startWatch(grant: grant), words("watch_run.open"))
                guard let link = safePlanque.watchLink(data) else { throw KIFFError.unreadable }
                return link
            }
            connect.watchFrame = { [safePlanque] link in try await safePlanque.watchFrame(link) }
            needsYou.siteSignIn = siteSignIn
            // Your turn: planque's live view for a step a taf handed the person, or a send it held, and its Not now, each
            // asked as Sign in again is.
            needsYou.handView = { [routine] turn in
                let data = try await routine(.handView(grant: turn.grant, hand: turn.hand), turn.words.title)
                return try JSONDecoder().decode(SiteSignInView.self, from: data)
            }
            needsYou.handDecline = { [routine] turn in
                _ = try await routine(.handDecline(grant: turn.grant, hand: turn.hand), turn.words.notNow ?? turn.words.ok ?? turn.words.title)
            }
            // The pictures a paired Chrome kept before a step: planque's safe reads, signed by the device key.
            record.chromeShots = { [account, safePlanque] operation in
                guard let sign = account.signMessage else { return [] }
                return try await safePlanque.chromeShots(operation: operation, signedBy: sign)
            }
            record.chromeShot = { [account, safePlanque] step in
                guard let sign = account.signMessage else { return .failed }
                return await safePlanque.chromeShot(step: step, signedBy: sign, sha256: { Data(SHA256.hash(data: $0)) })
            }
            // An API door's Reopen, Revoke and Remove are approved on the key, as a removal is.
            doorModels.signWithKey = signWithKey
            // A Slack door's subscription is stopped on planque's safe route, signed by the device key, before the door goes.
            doorModels.unsubscribe = { [account, safePlanque] grant, trigger in
                guard let sign = account.signMessage else { throw PlanqueClient.PlanqueError.notSigning }
                _ = try await safePlanque.safe(.deleteTrigger(grant: grant, trigger: trigger), signedBy: sign)
            }
            needsYou.answerWithKey = answerWithKey
            // A Mac that can't sign asks its phone for Approve once, on a session KIFF reads as `phone`.
            needsYou.mayAskPhone = { [accountModel] in accountModel.me?.asksPhone == true }
            // A held call's run is continued by its taf at tafs cloud, found by the call's agent in Home (`HeldContinue`).
            needsYou.tafOf = { [overview] agent in overview.tafs.first { $0.kiffAgent == agent }?.tafID }
            // A taf's name from Home's list, or from its tafs being set up (`setting_up`), which carry theirs.
            needsYou.nameOf = { [overview] agent in
                guard case .loaded(let page) = overview.state else { return nil }
                return page.tafs.first { $0.kiffAgent == agent }?.name ?? page.settingUp.first { $0.kiffAgent == agent }?.name
            }
            needsYou.namesRead = { [overview] in if case .loading = overview.state { return false } else { return true } }
            // "Allow this from now on" confirms KIFF's draft on the key, as any act that grants authority.
            needsYou.approveWithKey = approveWithKey
            // An approval card's Card step: KIFF's draft confirm on the key, and the report signed by the device key.
            coach.approveWithKey = approveWithKey
            coach.signRequest = account.sign
            // A drafted door's approval: tafs cloud's door route on the key, as the doors' own acts.
            coach.signWithKey = signWithKey
        }
        // Any change of session (a sign-out, a pairing, a new sign-in) rebuilds this window:
        // what the old one started ends with it, as the iPad's `accountGeneration` bumps on
        // every account change (AppModel.swift:887, :1472).
        .onDisappear {
            coach.signedOut()
            for chat in tafChats.values { chat.signedOut() }
            tafChats = [:]
            pinSheet?.cancel()
            brief.endSession()
            connect.endSession()
            dataExport.end()
            voice.signedOut()
        }
        .task {
            // KIFF's and tafs cloud's lists are read again while the window is open, each on its own schedule, with jitter,
            // and not after 10 minutes in the background (`WindowReads`).
            while !Task.isCancelled {
                switch reads.plan(now: Date()) {
                case .all: await readRound()
                case .held:
                    await readHeld()
                    // While the window is in front, tafs cloud's mark says whether anything changed elsewhere since the Home it
                    // holds: a taf made on the phone, a card answered there. Everything is read again only where it moved.
                    if scenePhase == .active, await overview.changedSinceRead() { await readRound() }
                case .nothing: break
                }
                try? await Task.sleep(nanoseconds: UInt64(WindowReads.wait(random: Double.random(in: 0...1)) * 1_000_000_000))
            }
        }
        // Back in front, the lists are read again at once, as the iPad's `refresh()` when its
        // scene becomes active (TafsApp.swift:60-68), not only at the next round.
        .onChange(of: scenePhase) { phase in
            if reads.background(phase != .active, now: Date()) == .all { Task { await readRound() } }
        }
    }

    /// The window's sidebar and the screen chosen in it, under Coach.
    private var shell: some View {
        // Every choice in the sidebar closes the taf's page, the screen already open too.
        let choosing = Binding(get: { selection }, set: { selection = $0; openTaf = nil })
        return ShellView(selection: choosing, needsYou: needsYou.needsYouCount(onScreen: coachChatOnScreen), needsYouTitle: brief.brief == nil ? nil : brief.tabTitle(words), tafs: overview.listedTafs, noTafsLine: overview.hasNoTafs ? overview.noTafsLine : nil,
                  sharedWithMe: { Access.sharedWithMe(access[$0.id]) },
                  relevant: { [held = Set(heldRows.compactMap(\.agent))] in $0.relevant(held: held.contains($0.kiffAgent), now: Date()) },
                  settingUp: overview.settingUpList, discard: { await discardSettingUp($0) },
                  held: heldRows, tafPage: tafPage, openTaf: openTaf, open: open,
                  accountLine: accountModel.me?.email ?? accountModel.me?.account,
                  unreachable: overview.unreachable, retrying: overview.retrying, balance: accountModel.balance,
                  gallery: overview.gallery, openGallery: { showingGallery = $0 }, openRecipe: { openRecipe = $0 }, newTaf: newTaf, screen: { screen in
            switch screen {
            // A taf's held replies are answered on its door's page, so its row opens Setup, where its doors are.
            case .needsYou: return AnyView(BriefScreen(model: brief, needsYou: NeedsYouView(model: needsYou, tafs: overview.tafs, answersHolds: accountModel.me?.answersHolds ?? true, managesCards: accountModel.me?.managesCards ?? true, allowIsLive: accountModel.me?.allowIsLive ?? false,
                                                                                            openKnocks: { open($0, on: .setup) }, answered: { await needsYou.load(); await readTafs() },
                                                                                            mayUseCoach: mayUseCoach, openCoach: openCoachWaiting, openCoachChats: openCoachChats, backToChat: openAskingChat, openReply: openReplyWaiting, openSignInAgain: openSignInAgain, setAsideDone: { coach.setAside(chats: $0); await readTafs() },
                                                                                            alerts: alerts),
                                                       beyond: briefBeyond, tafs: overview.tafs, zone: accountModel.me?.timeZone, startNextMove: mayUseCoach ? startNextMove : nil,
                                                      openTaf: { open($0, on: .activity) },
                                                      openSignInAgain: openSignInAgain))
            case .overview: return AnyView(OverviewView(model: overview, held: heldRows, openNeedsYou: { selection = .needsYou }, openTaf: open,
                                                        needsCount: needsYou.needsYouCount(), needsWords: NeedsYouCount.words(needsYou.countParts(), words),
                                                        people: people, manages: { Access.manages(access[$0.id]) }, readShares: { [account] in try await account.shares(agent: $0) },
                                                        mayUseCoach: mayUseCoach, ownWords: startNewTaf, hand: handToCoach,
                                                        handSay: { if mayUseCoach { panel.handRecipe($0, to: coach) } },
                                                        chromeOffered: chromes.chromes != nil, discard: { await discardSettingUp($0) },
                                                        // The sample's next round, then every list read again, as after any act here.
                                                        playNextSample: playNextSample.map { play in { if play() { Task { await readRound() } } } }))
            case .record: return AnyView(RecordView(model: record, tafs: overview.tafs, timeZone: accountModel.me?.timeZone))
            case .calendar: return AnyView(CalendarView(model: calendar, tafs: overview.tafs, open: { open($0) }))
            case .usage: return AnyView(UsageView(model: usage, managesBilling: accountModel.me?.managesBilling ?? true,
                                                  tafName: { id in overview.tafs.first { $0.tafID == id }?.name }))
            case .connectApps: return AnyView(ConnectAppsView(model: connect, tafs: overview.tafs, connectable: overview.tafs.filter { $0.tafID != nil && Access.manages(access[$0.id]) }, managesCards: managesCards, openCoach: openCoach, askCoach: askCoachToConnect, handCoach: startNextMove,
                                                              chromes: chromes.chromes != nil || chromes.unread ? chromes : nil))
            // Coach is never a screen of its own: it opens over the one chosen (`coachPanel`).
            case .coach: return nil
            case .account: return AnyView(accountScreen)
            }
        }, startNewTaf: startNewTaf, openCoach: openCoach,
                  coachOpen: panel.open,
                  haltAll: AccountHalt.shown(managesCards: managesCards, tafs: overview.tafs, halt: accountHalt.halt.state) ? accountHalt : nil, halted: { await readTafs() })
    }

    /// Coach, in its panel: Back closes it, ⤢ fills the window. A hand-over's taf, and Plan &
    /// usage, open under it with Coach closed, as the iPad's `requestedTaf` with `coachOpen = false`.
    private var coachPanel: some View {
        CoachView(model: coach, canApprove: false, openTaf: openHandedOver,
                  listed: Set(overview.tafs.map(\.id)), tafCount: overview.tafs.count, managesCards: accountModel.me?.managesCards ?? true,
                  openUsage: { panel.close(); selection = .usage }, mayUseCoach: mayUseCoach, start: coachStart, askPhone: coachAskPhone,
                  cancelAskPhone: { [coach, account] in await coach.cancelStartAsk(account: account) },
                  askPhoneTools: coachAskPhoneTools,
                  cancelAskPhoneTools: { [coach, account] in await coach.cancelToolsAsk(account: account) },
                  askPhoneGrant: coachAskPhoneGrant,
                  cancelAskPhoneGrant: { [coach, account] card in await coach.cancelGrantAsk(card, account: account) },
                  askPhoneCard: coachAskPhoneCard, addPhone: coachAddPhone,
                  askTenant: account.session.tenant, close: closeCoach,
                  timeZone: accountModel.me?.timeZone, fullScreen: $panel.full, tafs: overview.tafs,
                  managesTaf: { id in overview.tafs.first { $0.tafID == id }.map { Access.manages(access[$0.id]) } ?? false },
                  openTafSetup: { id in
                      guard let taf = overview.tafs.first(where: { $0.tafID == id }) else { return }
                      panel.close()
                      open(taf, on: .setup)
                  },
                  tafsRead: overviewRead, openTafChat: openAskedTaf,
                  // tafs cloud's one answer for who may ask a taf (`may_ask`): this app works out no rule of its own.
                  usesTaf: { id in overview.tafs.first { $0.tafID == id }?.mayAsk == true },
                  versions: versionsModel, tafPages: installingPages, dictation: dictation,
                  hints: Dictating.hints(tafs: overview.tafs.map(\.name)))
        .overlay(alignment: .top) { moreNeedYouPill }
    }

    /// Whether the tafs list was read: an `ask_taf` card for a taf it doesn't hold says it's gone only then.
    private var overviewRead: Bool { if case .loaded = overview.state { return true } else { return false } }

    /// `ask_taf`'s button: the taf's own chat under Coach, which closes, with Coach's handed words ahead of what's typed there,
    /// once for each card; nothing is sent, and the person sends it.
    private func openAskedTaf(_ id: String, _ words: String, _ card: String) {
        guard let taf = overview.tafs.first(where: { $0.tafID == id }) else { return }
        panel.close()
        open(taf)
        if askTafOpened.insert(card).inserted, let chat = tafChats[id] {
            chat.draft = [words, chat.draft].filter { !$0.isEmpty }.joined(separator: "\n")
        }
    }

    /// A hand-over's See it on: the taf's page under Coach, which closes; the Overview when the
    /// list doesn't have it.
    private func openHandedOver(_ agent: String?) {
        panel.close()
        if let taf = overview.tafs.first(where: { $0.id == agent }) { open(taf) } else { openTaf = nil; selection = .overview }
    }

    /// A taf's page that installs versions with this Mac's key, as the taf's own page does: its page, and Coach's dial draft.
    private func installingPages(_ id: String) -> TafPagesModel {
        let pages = TafPagesModel(cloud: cloud, taf: id, proof: { await setupProof() }, runs: runs)
        // A version's trial: KIFF's draft read here, its confirm on the security key, going back with the device key.
        pages.account = account
        pages.confirmWithKey = approveWithKey
        // A version with no Card to confirm: the key signs its `…/live`, as the iPad's approval key does.
        pages.signWithKey = signWithKey
        pages.viewOnly = accountModel.me?.viewOnly == true
        usage.viewOnly = accountModel.me?.viewOnly == true
        // A Mac added with a phone is view-only here and asks that phone: a version's Approve goes there (`asksPhoneForVersions`).
        pages.asksPhone = accountModel.me?.asksPhone == true
        // A version installed with a new Card: the tafs read again, so its page shows the Card at once.
        pages.refreshTafs = { await readTafs() }
        // A version live here answers Coach's held install of it: Coach's agent is read when it's needed.
        pages.installedVersion = { taf, n in
            let coach = ((try? await cloud.coach()) ?? nil)?.kiffAgent
            await needsYou.answerCoachInstall(taf: taf, n: n, coach: coach)
        }
        return pages
    }

    /// A taf's versions, for a new version's See version in Coach.
    private func versionsModel(_ tafID: String) -> TafPagesModel? {
        TafPagesModel(cloud: cloud, taf: tafID, proof: { await setupProof() }, runs: runs)
    }

    /// One round: the held calls and the tafs side by side, as the iPad's `refresh`
    /// (AppModel.swift:1815-1821): neither waits for the other. The tafs, for the sidebar and the
    /// Overview, are read with each round, so a taf made in Coach shows without opening the
    /// Overview; what this person may do with each is read after the list, as there (`readTafs`).
    private func readRound() async {
        async let held: Void = needsYou.load()
        async let tafs: Void = readTafs()
        // Coach's agent, once: Home lists no Coach, and its held calls are named and answered by it.
        if needsYou.coachAgent == nil, let agent = ((try? await cloud.coach()) ?? nil)?.kiffAgent { needsYou.coachAgent = agent }
        // Your brief with each round, as the iPad's `refresh` reads it with the list.
        async let read: Void = brief.load()
        _ = await (held, tafs, read)
        announceHeld()
    }

    /// The held calls alone, between the lists' reads: what Needs you and its alerts wait on.
    private func readHeld() async {
        await needsYou.load()
        announceHeld()
    }

    private func announceHeld() {
        if case .loaded(let calls) = needsYou.state {
            let fresh = announced.new(in: calls).map { Announcement($0, words: words) }
            // The sample's newly held calls alert as the iPad's sample does: macOS is asked at the first, since Account ›
            // Alerts' Turn on takes KIFF.
            if inSample { notifier.announceSample(fresh) } else { notifier.announce(fresh) }
        }
    }

    /// The tafs, then what this person may do with each, as the iPad's `refresh()` with its
    /// `refreshAccess` (AppModel.swift:1894-1896, 1118-1122): access decides Halt, so it's read
    /// with the list, once the list has read. A read that fails keeps what was read.
    private func readTafs() async {
        await overview.load()
        // Home's steps, Coach's waiting chats and its count for Needs you, as the iPad's `show` takes them with each read.
        switch overview.state {
        case .loaded(let page): needsYou.show(page)
        case .unread(let why): needsYou.homeUnread(why)
        case .loading: break
        }
        // The account's halt, read with the list when no taf runs, for the sidebar's Halt all.
        if AccountHalt.readsWithList(managesCards: managesCards, tafs: overview.tafs) { await accountHalt.refresh() }
        guard case .loaded = overview.state, let read = try? await account.myAccess() else { return }
        access = read
    }

    /// What Needs you holds that the brief doesn't show, matched item by item (`BriefModel`):
    /// held calls and steps by their ids, and what the brief can't carry counted.
    private var briefBeyond: Int {
        guard case .loaded(let calls) = needsYou.state else { return 0 }
        let parts = needsYou.countParts()
        return brief.needsYouBeyond(heldIDs: calls.map(\.id), stepIDs: needsYou.steps.map(\.handoff), others: parts.unproven + parts.cardUnits + parts.coachWaiting)
    }

    /// Who manages the account's Cards (KIFF's `cards.manage`): Halt all is theirs.
    private var managesCards: Bool { accountModel.me?.managesCards ?? true }

    /// Coach's chat on screen, which Needs you leaves out, as the iPad's `coachChatOnScreen`.
    private var coachChatOnScreen: String? { panel.open ? coach.shownSession : nil }

    /// Needs you's Open Coach, as the iPad's `openCoachWaiting`: Coach on that chat; Coach alone without one.
    private func openCoachWaiting(_ waiting: CoachWaiting) {
        guard mayUseCoach else { return }
        let session = waiting.session
        let chat = coach
        Task { await panel.openWaiting(session, in: chat) }
    }

    /// Back to the chat that asked after an approval on Needs you (design/approve-back-to-chat-mockup), as the iPad's
    /// `goBack`: Coach on its chat for Coach, else the taf on its chat at that session, with how many more need you at its
    /// top. A taf this Mac doesn't list, or Coach for someone who may not use it, opens nothing: Needs you stays.
    private func openAskingChat(_ chat: HeldContinue.AskingChat) {
        if chat.taf == CoachStart.agentID {
            guard mayUseCoach else { return }
            let coach = self.coach
            Task { await panel.openWaiting(chat.session, in: coach) }
        } else {
            guard let taf = overview.tafs.first(where: { $0.tafID == chat.taf }) else { return }
            panel.close()
            open(taf, on: .chat)
            guard let tafChat else { return }
            Task { await tafChat.open(chat: chat.session) }
        }
        let more = needsYou.needsYouCount()
        moreNeedYou = more > 0 ? more : nil
    }

    /// "{n} more need you" over the chat an approval went back to: a click opens Needs you; it goes when clicked or when
    /// that chat closes (design/approve-back-to-chat-mockup, frame 3).
    @ViewBuilder private var moreNeedYouPill: some View {
        if let more = moreNeedYou {
            MoreNeedYouPill(count: more) {
                moreNeedYou = nil
                panel.close()
                openTaf = nil
                selection = .needsYou
            }
            .onDisappear { moreNeedYou = nil }
        }
    }

    /// Needs you's Open on a taf's question, as Android's: the taf on the chat its run waits in, where a reply answers it.
    /// A taf this Mac doesn't list opens nothing.
    private func openReplyWaiting(_ waiting: ReplyWaiting) {
        guard let target = ReplyWaitingOpen.target(waiting, in: overview.tafs) else { return }
        open(target.taf, on: target.tab)
        guard let chat = tafChat else { return }
        Task { await chat.open(chat: target.session) }
    }

    /// Sign in again on Your brief's or Needs you's card for an app whose sign-in ended: Connect apps, on its Apps tab, with
    /// that connection's own Sign in again (`ConnectAppsModel.signInAgain`), never the tab last open there.
    private func openSignInAgain(_ connection: SignInAgain) {
        openTaf = nil
        selection = .connectApps
        let connect = self.connect, tafs = overview.tafs
        Task { await connect.signInAgain(connection, tafs: tafs) }
    }

    /// The brief's next move, in Coach's box to edit and send, as the iPad's `startNextMove`.
    private func startNextMove(_ words: String) {
        guard mayUseCoach else { return }
        panel.hand(words, to: coach)
    }

    /// The calls held for the person, for the sidebar, each with its taf's name.
    private var heldRows: [HeldRow] {
        guard case .loaded(let calls) = needsYou.state else { return [] }
        return calls.map { HeldRow($0, tafs: overview.tafs) }
    }

    /// The session's security-key side, for what grants authority on this Mac: only on the security
    /// key's route (`ApprovalRoute.passkey`), with
    /// the key that goes with this Mac. Never the device key in its place.
    private var passkeySession: PasskeySession? {
        guard route == .passkey, let securityKey else { return nil }
        return PasskeySession(transport: account.transport, session: account.session, language: account.language,
                              approver: PasskeyApprover(authenticator: FidoKey(), credentialID: securityKey, sha256: PasskeyCrypto.sha256))
    }

    /// Coach's Start, on a Mac that may start it (`CoachStart.mayStart`), or while tafs cloud's start is Coach talking
    /// first (`talksFirst`, `CoachStart.mayTalkFirst`), on any Mac once Account is read; nil otherwise, whose Coach says so
    /// and follows the start made on the phone.
    private var coachStart: (() async -> Void)? {
        guard talksFirst || CoachStart.mayStart(route: route, approval: passkeySession) else { return nil }
        return { await startCoach() }
    }

    /// Asks the phone for Coach's start (3.1), on a Mac that can't start it: on the phone's route, for a session that asks its
    /// phone and signs with its device key. Nil draws the line for a device that can't approve.
    private var coachAskPhone: (() async -> Void)? {
        guard coachStart == nil, route == .phoneOrPasskey, accountModel.me?.asksPhone == true, account.sign != nil else { return nil }
        return { [coach, account] in await coach.askPhoneToStart(account: account) }
    }

    /// Asks the phone for Coach's tools step once Coach exists (3.1), on the phone's route, for a session that asks its phone
    /// and signs with its device key, as the start's ask. Nil: the step says where to give them.
    private var coachAskPhoneTools: (() async -> Void)? {
        guard route == .phoneOrPasskey, accountModel.me?.asksPhone == true, account.sign != nil else { return nil }
        return { [coach, account] in await coach.askPhoneForTools(account: account) }
    }

    /// Asks the phone for a Coach connection's approve (3.1), on the phone's route, for a session that asks its phone and
    /// signs with its device key, as the tools step's ask. Nil: the card says where to approve.
    private var coachAskPhoneGrant: ((Thread.Card) async -> Void)? {
        guard route == .phoneOrPasskey, accountModel.me?.asksPhone == true, account.sign != nil else { return nil }
        return { [coach, account] card in await coach.askPhoneForGrant(card, account: account) }
    }

    /// Asks the phone for an approval card's own Card (3.1), where this Mac can't sign it: on the phone's route, for a session
    /// that asks its phone and signs with its device key, as a connection's ask. Nil: the card says where to approve.
    private var coachAskPhoneCard: ((Thread.Card) async -> Void)? {
        guard route == .phoneOrPasskey, accountModel.me?.asksPhone == true, account.sign != nil else { return nil }
        return { [coach, account] card in await coach.approveCardOnPhone(card, account: account) }
    }

    /// Adds this Mac with a phone, from a Coach card there's no phone to approve for yet (KIFF reads this session as view
    /// only): Coach's panel closes, so the page that adds it is seen.
    private var coachAddPhone: (() -> Void)? {
        guard accountModel.me?.viewOnly == true else { return nil }
        return { [addThisMac] in
            panel.close()
            addThisMac()
        }
    }

    /// tafs cloud's start is Coach talking first, and this Mac's session may send it (`CoachStart.mayTalkFirst`).
    private var talksFirst: Bool {
        coach.talksFirst != nil
            && CoachStart.mayTalkFirst(viewOnly: accountModel.me?.viewOnly)
    }

    /// Starts Coach on the security key's route, as Windows' `StartAsync`: Setup's draft approved
    /// by the key through the PIN sheet; then planque's calls and KIFF's mint signed by the device
    /// key with no prompt (`signConfirmed`). planque's signer is armed only inside the enrolment,
    /// after the approval and its account check, and cleared when it ends (`AppModel.swift:7569-7575`).
    @MainActor private func startCoach() async {
        // Coach talks first: its agent alone, with the device key; no PIN sheet, no planque yet.
        if talksFirst {
            await coach.startTalksFirst(account: account, words: words)
            return
        }
        guard let passkey = passkeySession else { return }
        let key = deviceKey, reason = words("coach.prompt.connect_tools_mac")
        await coach.startSetup(account: account, approval: passkey,
                               sign: { body in
                                   try await askSecurityKey(why: words(CoachStart.reasonKey)) { pin in try await passkey.signDraft(body, pin: pin) }
                               },
                               confirm: { try await NeedsYouModel.confirmOwnerForCore(reason) },
                               enrol: { [planque, account, enrolWindow] ended in
                                   // planque's enrolment is a routine route: in a window this Mac's security key opens,
                                   // with a minute left at least, or on the phone. Never the device key alone.
                                   let opened = await enrolWindow(reason)
                                   guard case .success(let window) = opened else {
                                       if case .failure(let stop) = opened { return stop.stop }
                                       return .notSetUp(why: .fromPhone)
                                   }
                                   planque.tenant = account.session.tenant
                                   planque.signer = account.signMessage
                                   planque.bodyHash = Signing.sha256Hex
                                   planque.transport = NetworkTransport(base: URL(string: PlanqueClient.baseURL)!)
                                   planque.window = window
                                   defer { planque.window = nil }
                                   defer { planque.signer = nil }
                                   return await PlanqueEnrolment.enrol(planque: planque, account: account, deviceKey: key, ended: ended)
                               },
                               words: words)
    }

    /// How an enrolment's window didn't open: the step ended (the key's sheet closed) or it goes to the phone.
    struct EnrolWindowStop: Error { let stop: PlanqueEnrolment.Stop }

    /// The approval window an enrolment runs in (`RoutineWay`): opened by this Mac's security key with its hardware
    /// device key, and with a minute left at least (`RoutineWay.enrols`). Else how the step ends: on the phone, or
    /// ended when the person closed the key's sheet.
    private var enrolWindow: (String) async -> Result<String, EnrolWindowStop> {
        { [account, accountModel, approveWithKey] reason in
            let way = RoutineWay.of(approvalMode: accountModel.me?.approvalMode, keyStore: account.keyStore,
                                    hasApprovalKey: false, hasSecurityKey: approveWithKey != nil)
            guard way == .window, let approveWithKey else { return .failure(EnrolWindowStop(stop: .notSetUp(why: .fromPhone))) }
            let act = KeyAct.openWindow(device: try? await account.thisDeviceID(), nonce: Signing.nonce(),
                                        expires: KIFFMessage.time(Date().addingTimeInterval(300)))
            let answer: Data
            do {
                answer = try await approveWithKey(act, reason)
            } catch {
                // The person closed the key's sheet: the step ends, as any cancel does.
                return .failure(EnrolWindowStop(stop: PlanqueEnrolment.cancelled(error) ? .ended : .notSetUp(why: .fromPhone)))
            }
            guard let window = KeyAct.openedWindow(answer),
                  RoutineWay.enrols(windowEnds: KeyAct.openedWindowEnds(answer), now: Date()) else {
                return .failure(EnrolWindowStop(stop: .notSetUp(why: .fromPhone)))
            }
            return .success(window)
        }
    }

    /// One act approved by this Mac's security key (`KeyAct`, `PasskeySession.approved`), named in the PIN sheet; nil
    /// when this Mac has no key on the security key's route, so the act says to approve elsewhere, as before.
    /// planque for its safe routes, each signed by the device key for that one request, as Account › Chrome's.
    private var safePlanque: PlanqueClient {
        planque.tenant = account.session.tenant
        if planque.transport == nil { planque.transport = NetworkTransport(base: URL(string: PlanqueClient.baseURL)!) }
        return planque
    }

    private var approveWithKey: ((KeyAct, String) async throws -> Data)? {
        guard let passkey = passkeySession else { return nil }
        return { act, title in
            try await askSecurityKey(act: title) { pin in try await passkey.approved(method: act.method, path: act.path, body: act.body, pin: pin) }
        }
    }

    /// An answer that grants authority on this Mac's security key (`PasskeySession.approveOnce`, `extraRoom`), named in
    /// the PIN sheet as the iPad's prompt ("Answer {summary}"); nil without a key on the security key's route, so the
    /// card says to approve elsewhere. A refusal is never the key's.
    private var answerWithKey: ((HeldCall, Answer) async throws -> Void)? {
        guard let passkey = passkeySession else { return nil }
        return { call, answer in
            let title = words("needs_you.prompt.answer", ["summary": call.title ?? call.action])
            switch answer {
            case .approveOnce: try await askSecurityKey(act: title) { pin in try await passkey.approveOnce(call, pin: pin) }
            case .changeCard: try await askSecurityKey(act: title) { pin in try await passkey.extraRoom(call, pin: pin) }
            case .reject: throw PasskeyRefusal.notAnApproval
            }
        }
    }

    /// The security key's assertion over one act's request, named in the PIN sheet, without sending it (a taf's removal
    /// signs before its Cards are revoked); nil without a key on the security key's route.
    private var signWithKey: ((KeyAct, String) async throws -> String)? {
        guard let passkey = passkeySession else { return nil }
        return { act, title in try await askSecurityKey(act: title) { pin in try await passkey.assertion(for: act, pin: pin) } }
    }

    /// Discard for a taf being set up that this person started (Home's `setting_up[].discard`), as the iPad's
    /// `discardSettingUp`, on the security key (`SettingUpDiscard`); without a key, it says to approve on another device.
    private func discardSettingUp(_ setting: SettingUp) async -> String? {
        guard let sign = signWithKey else { return words("approval.device_can_not_approve_approve") }
        let account = account, cloud = cloud
        let done = await SettingUpDiscard.discard(setting, cardsLeftBefore: discardCardsLeft[setting.kiffAgent] ?? [], words: words,
                                                  sign: sign, revoke: { try await account.revoke(cardID: $0) },
                                                  send: { try await cloud.discardSettingUp(setting.kiffAgent, assertion: $0) })
        discardCardsLeft[setting.kiffAgent] = done.cardsLeft.isEmpty ? nil : done.cardsLeft
        await readTafs()
        return done.said
    }

    /// Asks this Mac's security key through the PIN sheet: its PIN, then its touch, as many tries
    /// as the person makes; it answers once the key approved, or throws once the sheet is closed.
    @MainActor private func askSecurityKey<Answer>(act: String? = nil, why: String? = nil,
                                                   _ ask: @escaping (SecurityKeyPIN) async throws -> Answer) async throws -> Answer {
        try await withCheckedThrowingContinuation { continuation in
            var answer: Answer?
            pinSheet = PINSheetModel(words: words, act: act, why: why, attempt: { pin in answer = try await ask(pin) },
                                     readTries: { try await FidoKey().triesLeft() },
                                     done: { error in
                                         pinSheet = nil
                                         if let error { continuation.resume(throwing: error) }
                                         else if let answer { continuation.resume(returning: answer) }
                                         else { continuation.resume(throwing: CancellationError()) }
                                     })
        }
    }

    /// This device's planque proof for a taf's Setup, as the iPad's `loadTafSetup`: the account's
    /// tenant, signed with the device key and no prompt (`signConfirmed`: it reads, it grants
    /// nothing); nil when it can't be made.
    private func setupProof() async -> String? {
        guard let sign = account.signMessage else { return nil }
        planque.tenant = account.session.tenant
        return try? await planque.grantsReadProof(signedBy: sign)
    }

    /// Opens a taf's page, with its own chat. An agent tafs doesn't run has no page.
    private func open(_ taf: Home.Taf) { open(taf, on: .chat) }

    private func open(_ taf: Home.Taf, on tab: TafView.Tab) {
        guard let id = taf.tafID else { return }
        tafTab = tab
        let chat = tafChats[id] ?? CoachModel(cloud: cloud, taf: Coach(id: id, name: taf.name), streamer: streamer)
        tafChats[id] = chat
        tafChat = chat
        let pages = installingPages(id)
        // Resume on this Mac's security key, when it has one (kiff/cloud#96), for this taf's KIFF agent.
        pages.halt.approveWithKey = approveWithKey
        pages.tafName = taf.name
        pages.halt.agent = taf.kiffAgent
        pages.halt.name = taf.name
        // Revoke, as the iPad's: each Card revoked in KIFF, then the list read again.
        pages.viewOnly = accountModel.me?.viewOnly == true
        usage.viewOnly = accountModel.me?.viewOnly == true
        pages.revokeCards = { [account] ids in
            for id in ids { try await account.revoke(cardID: id) }
            await readTafs()
        }
        // Remove for good on this Mac's security key, as the iPad's `removeTaf`.
        if let sign = signWithKey {
            let cardIDs = taf.cards.map(\.id), name = taf.name, words = self.words
            pages.removalPreview = { [cloud] in try? await cloud.removalPreview(id) }
            pages.removeForGood = { [account, cloud] in
                let said = await TafRemoval.remove(taf: name, cloudID: id, cardIDs: cardIDs, words: words, sign: sign,
                                                   revoke: { try await account.revoke(cardID: $0) },
                                                   remove: { try await cloud.remove(id, assertion: $0) })
                await readTafs()
                return said
            }
        }
        // Disconnect on a connection tafs cloud offered as unused: after tafs cloud's check, the usual disconnect at planque
        // (Touch ID, or the phone), as in Connect apps; what it says, nil for nothing.
        let connect = self.connect
        pages.endUnused = { grant, prompt in
            let id = "unused:" + grant
            await connect.disconnect(grant, prompt: prompt, id: id)
            return connect.notes[id]
        }
        tafPages = pages
        openTaf = taf.id
    }

    /// Closes Coach, back to the screen under it, as the iPad's Coach mode's Back: that screen,
    /// a taf's page and its tab too, is as it was.
    private func closeCoach() { panel.close() }

    /// The sidebar's Coach, as the iPad's `openCoach` (AppModel.swift:6767-6778): it only opens
    /// Coach, over the screen. Coach closes from its own Back (Esc too).
    private func openCoach() { panel.openCoach() }

    /// Coach on its own list of chats, from Needs you's line of setups not finished: Coach opens, then its list.
    private func openCoachChats() {
        guard mayUseCoach else { return }
        panel.openCoach()
        coach.chatsAsked = true
    }

    /// Connected apps' Ask Coach (the owner's ruling): a new Coach conversation with "Help me connect {app} for a taf." in
    /// the box, nothing sent, then Coach opens. An app not listed: a new conversation, empty. Someone who may not use Coach
    /// gets Coach as it opens anywhere else.
    private func askCoachToConnect(_ app: String?) {
        if mayUseCoach {
            let name = (app ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            coach.askToConnect(name.isEmpty ? nil : words.line("connect.apps.ask_coach_first_message", ["app": name]))
        }
        openCoach()
    }

    /// Start a new taf, as the iPad's `startNewTaf` (AppModel.swift:6801-6804): a new
    /// conversation in Coach, so Coach mode's start shows, whether Coach was open or not. Own
    /// words and the gallery's own words come here, and the sidebar's + without a gallery.
    private func startNewTaf() { panel.startNewTaf(in: coach) }

    /// Whether this person may use Coach, as the iPad's `mayUseCoach`: KIFF's answer for Setup,
    /// else an account admin.
    private var mayUseCoach: Bool {
        Access.mayUseCoach(setup: access["setup"], capabilities: accountModel.me?.capabilities)
    }

    /// Start a new taf, as the iPad's + New (`HomeSplitView.startNewTaf`, HomeSplitView.swift:434-438):
    /// every ready-made job where tafs cloud sends the gallery; without it, a new conversation in
    /// Coach (`startNewTaf`).
    private func newTaf() {
        if overview.gallery != nil { showingGallery = .create } else { startNewTaf() }
    }

    /// What was chosen in the gallery, once it has closed, as the iPad's `actOnGalleryChoice`
    /// (HomeSplitView.swift:440-448): Coach opens over the Overview.
    private func actOnGalleryChoice() {
        guard let choice = galleryChoice else { return }
        galleryChoice = nil
        switch choice {
        case .recipe(let recipe): handToCoach(recipe)
        case .ownWords: startNewTaf()
        }
    }

    /// A recipe handed to Coach from the Overview or the gallery, as the iPad's `handRecipeToCoach`
    /// (AppModel.swift:8536-8542): a new conversation with its words in Coach's box, to edit and
    /// send. Nothing is sent.
    private func handToCoach(_ recipe: Recipes.Recipe) {
        guard mayUseCoach else { return }
        panel.handRecipe(recipe.say, to: coach)
    }

    /// Plan & usage in place of the taf's page, as the iPad's `usageRequested` from a health fix.
    static func showUsage(openTaf: inout String?, selection: inout Screen) {
        openTaf = nil
        selection = .usage
    }

    private var tafPage: AnyView? {
        guard let openTaf, let chat = tafChat, let taf = overview.tafs.first(where: { $0.id == openTaf }) else { return nil }
        return AnyView(TafView(taf: taf, chat: chat, pages: tafPages, manages: Access.manages(access[taf.id]),
                               halted: { await readTafs() },
                               // Plan & usage in place of the taf's page.
                               openUsage: { Self.showUsage(openTaf: &self.openTaf, selection: &self.selection) }, me: accountModel.me,
                               doors: doorModels.model(for: taf, cloud: cloud), doorsOffered: !overview.doorsOffered.isEmpty,
                               myEmail: accountModel.me?.email,
                               shareLine: ShareLine(agent: taf.kiffAgent, account: account, people: people, email: accountModel.me?.email,
                                                    taf: taf.name, approveWithKey: approveWithKey),
                               dictation: dictation, voice: voice, improveInCoach: improving(taf), askCoach: askingCoach(taf),
                               openConnect: { self.openTaf = nil; self.selection = .connectApps }, files: files,
                               ranOut: inSample ? [] : overview.ranOut(of: taf), ranOutUnread: !inSample && overview.ranOutUnread,
                               cloud: inSample ? nil : cloud,
                               endRanOut: { overview.endRanOut($0) },
                               record: record, tafs: overview.tafs, timeZone: accountModel.me?.timeZone,
                               needsYou: needsYou, answersHolds: accountModel.me?.answersHolds ?? true,
                               answered: { await needsYou.load(); await readTafs() }, tab: tafTab)
                        .overlay(alignment: .top) { moreNeedYouPill }
                        .id(taf.id))
    }

    /// Coach on a taf, a new conversation, as the iPad's `improveTaf` with `coachOpen`: for
    /// someone who manages the taf and may use Coach; nil for anyone else.
    private func improving(_ taf: Home.Taf) -> (() -> Void)? {
        guard let id = taf.tafID, mayUseCoach, Access.manages(access[taf.id]) else { return nil }
        let name = taf.name
        // Over the taf's page, which stays under Coach.
        return { panel.improve(CoachModel.Improving(id: id, name: name), in: coach) }
    }

    /// Ask Coach on a taf's `ask_coach` card, as the iPad's `askCoachAbout`: Coach on the taf with
    /// the card's words in its box, nothing sent; nil for someone who may not.
    private func askingCoach(_ taf: Home.Taf) -> ((String) -> Void)? {
        guard let id = taf.tafID, mayUseCoach, Access.manages(access[taf.id]) else { return nil }
        let name = taf.name
        let manages = Access.manages(access[taf.id])
        let may = mayUseCoach
        return { words in
            panel.ask(about: CoachModel.Improving(id: id, name: name), words: words, mayUseCoach: may, manages: manages, in: coach)
        }
    }

    private var accountScreen: some View {
        AccountView(model: accountModel, devices: devices, people: people, exportChats: exportChats, dataExport: inSample ? nil : dataExport, alerts: alerts, files: files, chrome: chromes, brand: brand, voice: inSample ? nil : voice,
                    tafName: { agent in overview.tafs.first { $0.id == agent }?.name },
                    open: { selection = $0 }, addThisMac: addThisMac, softwareKey: softwareKey, route: route, mayUseCoach: mayUseCoach, inSample: inSample, signOut: {
            // What waits for the internet goes with the session: asked once first, Stay signed in first.
            if WaitingAnywhere.shared.any { signOutLosesWaiting = true } else { Task { await signOut() } }
        })
        // tafs cloud couldn't stop alerting this Mac (PUSH=1 builds): sign-out stopped before KIFF was asked, so the
        // session is still here. Try again, or sign out anyway.
        .alert(words.line("alert.still_on_after_sign_out.title", ["device": words("device.mac")]),
               isPresented: Binding(get: { alertsLeftOn != nil }, set: { if !$0 { alertsLeftOn = nil } })) {
            Button(words.line("common.try_again")) { Task { await signOut() } }
            Button(words.line("alert.sign_out_anyway"), role: .destructive) { Task { await signOut(anyway: true) } }
            Button(words.line("common.cancel"), role: .cancel) {}
        } message: {
            Text(words.line("alert.still_on_after_sign_out.body", ["why": alertsLeftOn ?? ""]))
        }
        // KIFF didn't end the session: this Mac stays signed in and says why. On its own view, so macOS 12 shows each alert.
        .background(Color.clear.alert(words.line("settings.sign_out"),
                                      isPresented: Binding(get: { notSignedOut != nil }, set: { if !$0 { notSignedOut = nil } })) {
            Button(words.line("common.try_again")) { Task { await signOut() } }
            Button(words.line("common.cancel"), role: .cancel) {}
        } message: {
            Text(words.line("sign_in.not_signed_out_device", ["why": notSignedOut ?? "", "device": words("device.mac")]))
        })
        // Something still waits for the internet: signing out would lose it.
        .background(Color.clear.alert(words.line(WaitingAnywhere.Ask.signOut.keys.said), isPresented: $signOutLosesWaiting) {
            Button(words.line(WaitingAnywhere.Ask.signOut.keys.keep), role: .cancel) {}
            Button(words.line(WaitingAnywhere.Ask.signOut.keys.anyway), role: .destructive) { Task { await signOut() } }
                .accessibilityIdentifier("signout.waiting.anyway")
        })
    }

    /// Signs out, as every app does (`SignOutFlow`, kiff/tafs contracts/flows/sign-out.json): tafs cloud stops alerting
    /// this Mac first, while the session still reads (PUSH=1 builds only), tried three times, a second and three seconds
    /// apart. If it still can't, sign-out stops before KIFF is asked and says so (`alertsLeftOn`), unless the person signs
    /// out `anyway`. Then KIFF ends the session: only a 2xx or a 401 signs this Mac out. Any other answer, or none, keeps it
    /// signed in, says why (`notSignedOut`) and registers its alerts again.
    private func signOut(anyway: Bool = false) async {
        notSignedOut = nil
        let outcome = await SignOutFlow.run(
            anyway: anyway,
            inSample: inSample,
            takeBack: { await alerts.syncPush(signingOut: true, tries: 3) ? nil : (alerts.takeBackFailed ?? "") },
            endAtKIFF: { try await account.signOut() },
            registerAgain: { _ = await alerts.syncPush(again: true) },
            why: { NeedsYouModel.why($0) })
        switch outcome {
        case .asks(let why):
            alertsLeftOn = why
            return
        case .stays(let why):
            alertsLeftOn = nil
            notSignedOut = why
            return
        case .signedOut:
            alertsLeftOn = nil
        }
        // KIFF ended it: what's on its way for this session stops, and this Mac forgets it.
        endSession()
        // What's still on its way in a chat is the session before's.
        coach.signedOut()
        for chat in tafChats.values { chat.signedOut() }
        tafChats = [:]
        signedOut()
    }

    /// What's on its way for this session stops before it's signed out.
    private func endSession() {
        // A list read still on its way keeps nothing from here.
        overview.endSession()
        brief.endSession()
        // An ending of a connection on its way sends nothing more (`ConnectAppsModel.endSession`).
        connect.endSession()
        // No answer outlives the session it was started in.
        needsYou.cancelAnswers()
        usage.cancelAnswers()
    }
}
